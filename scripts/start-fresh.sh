#!/usr/bin/env bash
# start-fresh.sh — Remove every stack installed on this server, and the images
# the lab pulled, then install the same stacks again. Docker stays
# installed and active; settings (.env, .ai-engineering-lab.conf) are kept.
#
# Usage: ./scripts/start-fresh.sh [--dry-run] [--yes] [--keep-data | --delete-data] [--skip-backup]
#   --dry-run      Print what would happen and change nothing
#   --yes          Don't ask to confirm; without --delete-data the data is kept
#                  and without --skip-backup a backup of every volume is taken
#   --keep-data    Keep the data volumes (the default; don't ask)
#   --delete-data  Delete the data volumes too (don't ask)
#   --skip-backup  Don't offer the backup
#
# Order: show the plan → back up (asked) → keep or delete the volumes (asked)
# → remove the stacks → remove the images → install the same stacks in dependency order
# → refresh the dashboard. Stacks assigned to other servers are not touched.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

dry_run=false assume_yes=false data_choice="" skip_backup=false
for arg in "$@"; do
    case "$arg" in
        --dry-run) dry_run=true ;;
        --yes) assume_yes=true ;;
        --keep-data) data_choice=keep ;;
        --delete-data) data_choice=delete ;;
        --skip-backup) skip_backup=true ;;
        -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
    esac
done

ui_header "Start fresh"
exit_if_no_runtime "start fresh"
use_lab_docker_endpoint   # this server's own Docker, never a foreign DOCKER_HOST or context

# The runtime has to answer, or its stacks would look absent.
problem=$(runtime_query_problem)
if [ -n "$problem" ]; then
    if [ "$dry_run" = true ]; then
        ui_warning "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        echo "    The plan below can't list what is installed."
    else
        ui_error "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        echo "    Nothing was changed."
        exit 1
    fi
fi

load_config 2>/dev/null || true
refresh_states

# --- What exists ---
installed=()
for stack in "${STACK_ORDER[@]}"; do
    is_local_stack "$stack" || continue
    for svc in $(tr ',' ' ' <<< "${STACK_SERVICES[$stack]}"); do
        if [ -n "${SVC_STATE[$svc]:-}" ]; then installed+=("$stack"); break; fi
    done
done

# The stacks installed now, with what they need, in install order: what is
# installed again after the removal.
mapfile -t resolved < <(stack_deps_resolved "${installed[@]}")
reinstall=()
for stack in "${resolved[@]}"; do
    if is_local_stack "$stack" && ! stack_external "$stack"; then reinstall+=("$stack"); fi
done

# Every image the lab may have pulled: all stacks (as pinned here), helpers and
# the ones earlier versions used.
images=()
for stack in "${STACK_ORDER[@]}"; do
    IFS=',' read -ra imgs <<< "${STACK_IMAGES[$stack]}"
    images+=("${imgs[@]}")
done
images+=("${HELPER_IMAGES[@]}" "${LEGACY_IMAGES[@]}")
mapfile -t images < <(printf '%s\n' "${images[@]}" | awk 'NF && !seen[$0]++')

echo -e "  ${BOLD}Installed on this server${NC}"
if [ ${#installed[@]} -eq 0 ]; then
    echo "    (no stacks)"
fi
for stack in "${installed[@]}"; do
    echo "    • ${STACK_NAMES[$stack]}"
    echo -e "      ${DIM}volumes: ${STACK_VOLUMES[$stack]//,/, }${NC}"
    echo -e "      ${DIM}images:  ${STACK_IMAGES[$stack]//,/, }${NC}"
done
echo
echo -e "  ${BOLD}Then these are installed again${NC} (about $(( $(stacks_ram_total "${reinstall[@]}") / 1024 )) GB of RAM; this host has $(( $(host_ram_mb) / 1024 )) GB)"
for stack in "${reinstall[@]}"; do echo "    • ${STACK_NAMES[$stack]}"; done
echo
echo "  ${#images[@]} image names are removed (images another container still uses are kept)."
echo

if [ "$dry_run" = true ]; then
    echo -e "  ${BOLD}Dry run: nothing was changed.${NC} A real run would:"
    [ "$skip_backup" = true ] || echo "    1. offer a backup of every volume"
    echo "    2. ask whether to keep the data volumes (default) or delete them"
    echo "    3. remove the stacks above and the images"
    echo "    4. install: ${reinstall[*]}"
    echo "    5. refresh the dashboard"
    exit 0
fi

if [ "$assume_yes" = false ]; then
    ui_confirm "Remove ${#installed[@]} stack(s) and install them again?" || { echo "  Cancelled."; exit 0; }
fi

# --- Backup ---
if [ "$skip_backup" = false ] && [ ${#installed[@]} -gt 0 ]; then
    if [ "$assume_yes" = true ] || ui_confirm "Back up all volumes first?" Yes; then
        echo "Backing up..."
        if ! "$SCRIPT_DIR/backup.sh" --all; then
            ui_error "The backup failed. Nothing was removed."
            exit 1
        fi
    fi
fi

# --- Keep or delete the data ---
if [ -z "$data_choice" ]; then
    if [ "$assume_yes" = true ]; then
        data_choice=keep
    else
        choice=$(ui_choose "What about the data volumes?" \
            "Keep the data volumes (default)" "Delete the data volumes too") || { echo "  Cancelled."; exit 0; }
        case "$choice" in Delete*) data_choice=delete ;; *) data_choice=keep ;; esac
    fi
fi
if [ "$data_choice" = delete ] && [ "$assume_yes" = false ]; then
    ui_confirm "Delete the data volumes permanently?" || { echo "  Cancelled."; exit 0; }
fi

# --- Remove ---
failed=()
for stack in "${installed[@]}"; do
    if [ "$data_choice" = delete ]; then
        # Also removes the stack's own images.
        rc=0
        destroy_stack --no-confirm "$stack" || rc=$?
        [ "$rc" -eq 0 ] || failed+=("${STACK_NAMES[$stack]}")
    else
        remove_stack_keep_data "$stack" || failed+=("${STACK_NAMES[$stack]}")
    fi
done

echo "Removing images..."
for img in "${images[@]}"; do
    engine rmi "$img" >/dev/null 2>&1 && echo "  Removed $img"
done

# --- Install the same stacks again ---
install_failed=()
echo
for stack in "${reinstall[@]}"; do
    ui_section "── ${STACK_NAMES[$stack]} ──"
    "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}" || install_failed+=("${STACK_NAMES[$stack]}")
done

refresh_dashboard_status
refresh_states
echo
unhealthy=()
for stack in "${reinstall[@]}"; do
    for svc in $(tr ',' ' ' <<< "${STACK_SERVICES[$stack]}"); do
        [ "${SVC_STATE[$svc]:-}" = running ] || unhealthy+=("$svc")
    done
done

if [ ${#failed[@]} -eq 0 ] && [ ${#install_failed[@]} -eq 0 ] && [ ${#unhealthy[@]} -eq 0 ]; then
    ui_success "The stacks are running. Dashboard: http://localhost:8090"
    exit 0
fi
[ ${#failed[@]} -eq 0 ] || ui_error "Not fully removed: ${failed[*]}"
[ ${#install_failed[@]} -eq 0 ] || ui_error "Didn't install: ${install_failed[*]}"
[ ${#unhealthy[@]} -eq 0 ] || ui_warning "Not running: ${unhealthy[*]}"
echo "  Scroll up for the errors, then run ./scripts/health.sh."
exit 1
