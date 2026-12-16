#!/usr/bin/env bash
set -euo pipefail

# update.sh — Pull the repo, sync the installed stacks' definitions, re-pull
#             their pinned images and restart them.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ui_header "AI-LAB — Update"

exit_if_no_runtime "update"

# --- Sync repo and quadlet files ---

# is_stack_installed is defined in lib-ai-engineering-lab.sh

sync_repo() {
    echo "Pulling latest changes from git..."
    if git -C "$PROJECT_DIR" pull --ff-only; then
        echo -e "  ${GREEN}Repository updated${NC}"
    else
        echo -e "  ${YELLOW}Git pull failed — continuing with local files${NC}"
    fi
    echo

    echo "Syncing quadlet and config files for installed stacks..."
    local synced=0

    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if ! is_stack_installed "$stack"; then
            continue
        fi

        [ "$stack" != postgres ] || prepare_pgadmin

        # Quadlets or compose files, with this server's image pins applied,
        # and the stack's config files (STACK_CONFIG_FILES)
        stage_stack "$stack"
        copy_stack_config_files "$stack"

        echo -e "  ${GREEN}✓${NC} $stack"
        synced=$((synced + 1))
    done

    if [ "$synced" -eq 0 ]; then
        echo -e "  ${YELLOW}No installed stacks found to sync${NC}"
    fi

    # Reload systemd to pick up quadlet changes
    is_docker || systemctl --user daemon-reload
    echo
}

# STACK_NAMES, STACK_SERVICES, etc. are defined in lib-ai-engineering-lab.sh. The
# images to pull come from the repo's quadlets (stack_image_services), mapped
# through this server's pins (pinned_image).

# --- Core helpers ---

# Pull an image and optionally restart service(s).
# Usage: pull_and_restart <image> [service...]
pull_and_restart() {
    local image="$1"
    shift
    local services=("$@")

    echo "  Pulling $image..."
    local old_id new_id
    old_id=$(engine images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    engine pull "$image"

    new_id=$(engine images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    if [ "$old_id" = "$new_id" ] && [ -n "$old_id" ]; then
        echo -e "  ${GREEN}Already up to date${NC} ($image)"
    else
        echo -e "  ${CYAN}New image pulled${NC} ($image)"
    fi

    for svc in "${services[@]}"; do
        echo "  Restarting $svc..."
        service_ctl restart "$svc"
        echo -e "  ${GREEN}$svc restarted${NC}"
    done
}

# Data-driven update for simple stacks (pull image, restart service).
# Usage: update_stack <stack_key>
update_stack() {
    local key="$1"
    echo "Updating ${STACK_NAMES[$key]}..."

    # A locally built image is rebuilt instead of pulled.
    if [ "${STACK_BUILD[$key]:-pull}" = build ]; then
        build_stack_image "$key" --pull
        apply_stack "$key"
        echo
        return
    fi

    # Docker: compose pulls every image in the project and recreates only the
    # containers whose image changed.
    if is_docker; then
        compose_cmd "$key" pull
        compose_cmd "$key" up -d --remove-orphans
        echo
        return
    fi

    local -a pairs
    local pair
    mapfile -t pairs < <(stack_image_services "$key")
    for pair in "${pairs[@]}"; do
        pull_and_restart "$(pinned_image "${pair% *}")" "${pair#* }"
    done
    echo
}

# --- Custom update functions (non-trivial logic) ---

update_dashboard() {
    echo "Updating Dashboard..."

    # Pull newer images (no restart yet: the site and catalog go in first)
    local -a pairs
    local pair
    mapfile -t pairs < <(stack_image_services dashboard)
    for pair in "${pairs[@]}"; do
        pull_and_restart "$(pinned_image "${pair% *}")"
    done

    echo "  Refreshing the site and catalog.json..."
    seed_dashboard
    refresh_dashboard_status

    sync_status_timer

    echo "  Restarting the dashboard..."
    if is_docker; then
        apply_stack dashboard   # recreate if the pulled image changed
    fi
    service_ctl restart ailab-dashboard.service
    echo -e "  ${GREEN}Dashboard restarted${NC}"
    echo
}

# --- Update all (multi-server aware) ---
update_all() {
    sync_repo

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Updating stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            run_stack_update "$stack"
        fi
    done
    sync_status_timer
}

# Update one stack: its own update_<stack> function when it has one (only
# dashboard does), otherwise the generic update_stack. A stack that isn't
# installed is skipped: there's nothing to pull for or restart.
run_stack_update() {
    local stack="$1"
    if ! is_stack_installed "$stack"; then
        echo "Updating ${STACK_NAMES[$stack]}..."
        echo -e "  ${DIM}Not installed — skipping${NC}"
        echo
        return 0
    fi
    if declare -f "update_$stack" &>/dev/null; then
        "update_$stack"
    else
        update_stack "$stack"
    fi
}

# --- Main menu ---
update_options=("Update All" "Sync only")
for stack in "${STACK_ORDER[@]}"; do
    update_options+=("${STACK_NAMES[$stack]}")
done

selected=""
if [ "$HAS_GUM" = true ]; then
    padded=("${update_options[@]}")
    ui_pad_all padded
    selected=$(printf '%s\n' "${padded[@]}" | gum filter \
        --header="What would you like to update?" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
    selected=$(ui_rtrim "$selected")
else
    echo -e "  ${BOLD}What would you like to update?${NC}"
    echo
    echo -e "    ${CYAN}1${NC}) Update All ${DIM}(git pull + sync + pull images + restart)${NC}"
    echo -e "    ${CYAN}2${NC}) Sync only ${DIM}(git pull + copy quadlet/config files)${NC}"
    j=3
    for stack in "${STACK_ORDER[@]}"; do
        printf "    ${CYAN}%2d${NC}) %s\n" "$j" "${STACK_NAMES[$stack]}"
        j=$((j + 1))
    done
    echo -e "    ${DIM}q) Quit${NC}"
    echo
    read -rp "  Choose: " choice
    case "$choice" in
        1) selected="Update All" ;;
        2) selected="Sync only" ;;
        q|Q) echo "Bye."; exit 0 ;;
        *)
            if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 3 ] && [ "$choice" -le $(( ${#STACK_ORDER[@]} + 2 )) ]; then
                selected="${update_options[$((choice - 1))]}"
            else
                echo "  Invalid choice."; exit 1
            fi ;;
    esac
fi


case "$selected" in
    "Update All") update_all ;;
    "Sync only") sync_repo ;;
    *)
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                run_stack_update "$stack"
                break
            fi
        done
        ;;
esac

ui_success "Update complete"
refresh_dashboard_status
