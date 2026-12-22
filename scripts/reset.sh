#!/usr/bin/env bash
# reset.sh — Uninstall / reset the lab: remove everything this project created
# on this server (stacks with their containers, volumes, networks, images,
# compose files and config files; optionally its firewall rules and
# settings) so it can be reinstalled from scratch. Docker, gum, lingering,
# backups and anything the project didn't create are kept: nothing is pruned except with --full.
# If Docker is installed but can't be queried, it stops before removing
# anything (--dry-run lists what it can).
#
# Usage: ./scripts/reset.sh [--dry-run] [--yes] [--full] [--wipe-settings | --keep-settings]
#                           [--remove-firewall | --keep-firewall]
#        ./scripts/reset.sh --leftovers [--dry-run] [--yes]
#   --dry-run          List what would be removed and kept, then exit;
#                      changes nothing
#   --leftovers        Only remove what's left of stacks this project no
#                      longer has (their containers, networks and
#                      files); each of their volumes is asked about on its own.
#                      Can't be combined with --full or the settings and
#                      firewall options
#   --full             Also wipe ALL Docker data (docker system prune -a
#                      --volumes, then docker volume prune -a), not just the
#                      lab's
#   --yes              Skip the level menu and confirmations (defaults to the
#                      lab-only reset, keeping settings and firewall rules,
#                      and keeping the volumes of removed stacks; with
#                      --full those volumes are deleted too, not asked about)
#   --wipe-settings    Back up, then delete .env and .ai-engineering-lab.conf (the
#                      RUNTIME=/DOCKER_MODE= record is kept, since
#                      Docker stays installed)
#   --keep-settings    Keep .env and .ai-engineering-lab.conf (don't ask)
#   --remove-firewall  Delete the UFW rules tagged "ai-engineering-lab:" (don't ask)
#   --keep-firewall    Keep those UFW rules (don't ask)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
ENV_FILE="$AI_ENGINEERING_LAB_SETTINGS_DIR/.env"

level=""
dry_run=false
assume_yes=false
leftovers_only=false
settings_mode="ask"   # ask | wipe | keep
firewall_mode="ask"   # ask | remove | keep
full_only_opt=""      # first option given that --leftovers can't honor

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run|-n) dry_run=true ;;
        --full) level="full"; full_only_opt="${full_only_opt:-$1}" ;;
        --yes|-y) assume_yes=true ;;
        --leftovers) leftovers_only=true ;;
        --wipe-settings) settings_mode="wipe"; full_only_opt="${full_only_opt:-$1}" ;;
        --keep-settings) settings_mode="keep"; full_only_opt="${full_only_opt:-$1}" ;;
        --remove-firewall) firewall_mode="remove"; full_only_opt="${full_only_opt:-$1}" ;;
        --keep-firewall) firewall_mode="keep"; full_only_opt="${full_only_opt:-$1}" ;;
        -h|--help)
            # The comment block under the shebang.
            sed -n '1d; /^#/!q; s/^# \{0,1\}//p' "$0"
            exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
if [ "$leftovers_only" = true ] && [ -n "$full_only_opt" ]; then
    ui_error "--leftovers can't be combined with $full_only_opt"
    exit 1
fi
# Under --yes, leave firewall rules alone unless asked to remove them.
[ "$assume_yes" = true ] && [ "$firewall_mode" = "ask" ] && firewall_mode="keep"

title="Uninstall / Reset"
[ "$leftovers_only" = true ] && title="Remove leftovers of removed stacks"
if [ "$dry_run" = true ]; then
    ui_header "AI-LAB — $title (dry run)"
else
    ui_header "AI-LAB — $title"
fi

load_config 2>/dev/null || true

# A conf that still records Podman: stop before anything is removed.
refuse_podman_record

# Only this server's own Docker: a foreign DOCKER_HOST (ssh://, tcp://) or a
# remote docker context would send every removal below to another machine.
use_lab_docker_endpoint

HAVE_RUNTIME=false
runtime_chosen && runtime_installed && HAVE_RUNTIME=true
RT_NAME="Docker"

# --- Docker has to answer ---
# Otherwise its containers and volumes look absent: the definitions that point
# at them would be deleted and the reset reported as complete.
RUNTIME_OK=false
if [ "$HAVE_RUNTIME" = true ]; then
    problem=$(runtime_query_problem)
    if [ -z "$problem" ]; then
        RUNTIME_OK=true
    elif [ "$dry_run" = true ]; then
        ui_warning "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        echo "    Docker's containers, volumes, networks and images aren't listed below."
    else
        ui_error "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        echo "    Nothing was removed."
        exit 1
    fi
fi

# (runtime_query_problem above also refuses an answer that isn't confirmed to
# come from Docker, so a docker socket that links to Podman's is never used.)

# --- Leftovers of stacks this project no longer has ---
# Their deployed definitions and what those created; the stack inventory
# below can't see them. See collect_leftovers in lib-ai-engineering-lab.sh.

find_leftovers() {
    LEFTOVER_DEFS=() LEFTOVER_CONTAINERS=()
    LEFTOVER_NETWORKS=() LEFTOVER_VOLUMES=() LEFTOVER_IMAGES=()
    if [ "$RUNTIME_OK" = true ]; then
        collect_leftovers
    else
        mapfile -t LEFTOVER_DEFS < <(leftover_definitions)
    fi
}

show_leftovers() {
    [ ${#LEFTOVER_DEFS[@]} -gt 0 ] || return 0
    echo
    echo -e "  ${BOLD}Leftovers of stacks this project no longer has${NC}"
    print_leftovers
}

# Remove the leftovers (after the caller's confirmation); volumes are asked
# about one by one, or only listed under --yes.
clear_leftovers() {
    [ ${#LEFTOVER_DEFS[@]} -gt 0 ] || return 0
    echo "Removing leftovers of removed stacks..."
    if [ "$HAVE_RUNTIME" = true ]; then
        remove_leftovers
    else
        # Nothing runs without the runtime; only the deployed files are left.
        local x
        for x in "${LEFTOVER_DEFS[@]}"; do
            echo "  Removing $x"
            rm -rf "${x:?}"
        done
    fi
    if [ "$HAVE_RUNTIME" = true ] && [ ${#LEFTOVER_VOLUMES[@]} -gt 0 ]; then
        echo
        if [ "${level:-}" = "full" ]; then
            echo -e "  ${BOLD}Volumes of removed stacks${NC}"
            echo "    ${LEFTOVER_VOLUMES[*]}"
            echo "    These go with the full ${RT_NAME} reset you chose (it deletes every volume)."
        else
            echo -e "  ${BOLD}Volumes of removed stacks${NC} ${DIM}(never deleted without asking)${NC}"
            if [ "$assume_yes" = true ]; then
                remove_leftover_volumes --keep
            elif ui_confirm "Back up these volumes first?" Yes && ! backup_leftover_volumes; then
                ui_warning "Keeping every volume because the backup failed."
                remove_leftover_volumes --keep
            else
                remove_leftover_volumes
            fi
        fi
    fi
    echo
}

find_leftovers

if [ "$leftovers_only" = true ]; then
    if [ ${#LEFTOVER_DEFS[@]} -eq 0 ]; then
        ui_success "No leftovers of removed stacks on this server."
        exit 0
    fi
    show_leftovers
    echo
    if [ "$dry_run" = true ]; then
        ui_success "Dry run — nothing was changed."
        exit 0
    fi
    if [ "$HAVE_RUNTIME" = false ]; then
        ui_warning "${RT_NAME} isn't installed, so only the files above can be removed."
    fi
    if [ "$assume_yes" != true ] && \
       ! ui_confirm "Stop and remove the items above? (each volume is asked about separately)"; then
        echo "  Aborted."
        exit 0
    fi
    echo
    clear_leftovers
    ui_success "Leftovers removed"
    exit 0
fi

# --- Choose reset level ---

LEVEL_AI_ENGINEERING_LAB="Lab only — remove everything this project created (keeps other ${RT_NAME} data)"
LEVEL_FULL="Full ${RT_NAME} reset — the lab + ALL other ${RT_NAME} containers, images and volumes"
if [ -z "$level" ]; then
    if [ "$assume_yes" = true ] || [ "$dry_run" = true ] || [ "$HAVE_RUNTIME" = false ]; then
        level="ai-engineering-lab"
    else
        choice=$(ui_choose "How far should the reset go?" "$LEVEL_AI_ENGINEERING_LAB" "$LEVEL_FULL") || { echo "  Cancelled."; exit 0; }
        case "$choice" in
            "$LEVEL_FULL") level="full" ;;
            *) level="ai-engineering-lab" ;;
        esac
    fi
fi

# --- Stacks in scope (all known stacks assigned to this server) ---

to_reset=()
for stack in "${STACK_ORDER[@]}"; do
    if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
        to_reset+=("$stack")
    fi
done

# Image names as the runtime lists them: Docker drops docker.io/library/.
norm_image() {
    local i="$1"
    i="${i#docker.io/library/}"
    i="${i#docker.io/}"
    echo "$i"
}

# --- Live inventory ---
# Everything this project created that exists right now, queried from the
# runtime, systemd, the filesystem and UFW — not from stored state. Fills
# FOUND (one "kind|item|stack" per entry) and KEEP (lines to show as kept).

declare -A HAVE_CONTAINER=() HAVE_VOLUME=() HAVE_NETWORK=() HAVE_IMAGE=()
FOUND=()
SHARED_IMAGES=()
UFW_RULES=()      # "number|rule text", highest number first
UFW_STATUS=""     # "", "unavailable", "inactive", "no-sudo"

query_runtime() {
    HAVE_CONTAINER=() HAVE_VOLUME=() HAVE_NETWORK=() HAVE_IMAGE=()
    [ "$RUNTIME_OK" = true ] || return 0
    local x
    while read -r x; do [ -n "$x" ] && HAVE_CONTAINER["$x"]=1; done \
        < <(engine ps -a --format '{{.Names}}' 2>/dev/null || true)
    while read -r x; do [ -n "$x" ] && HAVE_VOLUME["$x"]=1; done \
        < <(engine volume ls --format '{{.Name}}' 2>/dev/null || true)
    while read -r x; do [ -n "$x" ] && HAVE_NETWORK["$x"]=1; done \
        < <(engine network ls --format '{{.Name}}' 2>/dev/null || true)
    while read -r x; do [ -n "$x" ] && HAVE_IMAGE["$(norm_image "$x")"]=1; done \
        < <(engine images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null || true)
}

query_firewall() {
    UFW_RULES=()
    UFW_STATUS=""
    if ! command -v ufw &>/dev/null; then UFW_STATUS="unavailable"; return 0; fi
    local out
    if ! out=$(sudo -n ufw status numbered 2>/dev/null); then
        if [ "$assume_yes" = true ] && [ "$firewall_mode" = "keep" ]; then
            UFW_STATUS="no-sudo"; return 0
        fi
        echo -e "  ${DIM}Checking the firewall rules (needs sudo)...${NC}"
        out=$(sudo ufw status numbered 2>/dev/null) || { UFW_STATUS="no-sudo"; return 0; }
    fi
    if grep -q '^Status: inactive' <<< "$out"; then UFW_STATUS="inactive"; return 0; fi
    local n rule
    while IFS= read -r line; do
        [[ "$line" =~ ^\[\ *([0-9]+)\]\ (.*#\ ai-engineering-lab:.*)$ ]] || continue
        n="${BASH_REMATCH[1]}"
        rule=$(echo "${BASH_REMATCH[2]}" | tr -s ' ')
        UFW_RULES=("${n}|${rule}" "${UFW_RULES[@]}")
    done <<< "$out"
}

inventory() {
    FOUND=()
    SHARED_IMAGES=()
    query_runtime
    local stack f svc vol img net c n_before
    local -a svcs vols imgs nets cfiles
    local -A listed_img=()
    for stack in "${to_reset[@]}"; do
        n_before=${#FOUND[@]}
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        IFS=',' read -ra imgs <<< "${STACK_IMAGES[$stack]}"
        IFS=',' read -ra nets <<< "${STACK_NETWORKS[$stack]:-}"
        IFS=',' read -ra cfiles <<< "${STACK_CONFIG_FILES[$stack]:-}"
        for svc in "${svcs[@]}"; do
            c=$(svc_container "$svc")
            [ -n "${HAVE_CONTAINER[$c]:-}" ] && FOUND+=("Container|$c|$stack")
        done
        [ -d "$COMPOSE_DEPLOY_DIR/$stack" ] && FOUND+=("Compose folder|$COMPOSE_DEPLOY_DIR/$stack|$stack")
        for f in "${cfiles[@]}"; do
            [ -n "$f" ] || continue
            [ -f "$(stack_config_dir "$stack")/$f" ] && FOUND+=("Config file|$(stack_config_dir "$stack")/$f|$stack")
        done
        for vol in "${vols[@]}"; do
            [ -n "${HAVE_VOLUME[$vol]:-}" ] && FOUND+=("Volume (data)|$vol|$stack")
        done
        for net in "${nets[@]}"; do
            [ -n "$net" ] || continue
            [ -n "${HAVE_NETWORK[$net]:-}" ] && FOUND+=("Network|$net|$stack")
        done
        # Images go under a stack only when the stack itself is installed;
        # an image several stacks use (caddy) is listed once.
        [ ${#FOUND[@]} -gt "$n_before" ] || continue
        for img in "${imgs[@]}"; do
            [ -n "${listed_img[$img]:-}" ] && continue
            if [ -n "${HAVE_IMAGE[$(norm_image "$img")]:-}" ]; then
                FOUND+=("Image|$img|$stack")
                listed_img["$img"]=1
            fi
        done
    done
    # Images of stacks that aren't installed any more, plus helper and
    # build-base images: removed in the shared cleanup.
    for stack in "${to_reset[@]}"; do
        IFS=',' read -ra imgs <<< "${STACK_IMAGES[$stack]}"
        SHARED_IMAGES+=("${imgs[@]}")
    done
    SHARED_IMAGES+=("${HELPER_IMAGES[@]}" "${LEGACY_IMAGES[@]}")
    for img in "${SHARED_IMAGES[@]}"; do
        [ -n "${listed_img[$img]:-}" ] && continue
        if [ -n "${HAVE_IMAGE[$(norm_image "$img")]:-}" ]; then
            FOUND+=("Image|$img|helper")
            listed_img["$img"]=1
        fi
    done
    if [ -n "${HAVE_NETWORK[$AI_ENGINEERING_LAB_NETWORK]:-}" ]; then
        FOUND+=("Network|$AI_ENGINEERING_LAB_NETWORK|shared")
    fi
    ! status_timer_installed || FOUND+=("Timer|$STATUS_UNIT.timer|shared")
    local r
    for r in "${UFW_RULES[@]}"; do FOUND+=("Firewall rule|${r#*|}|firewall"); done
    [ -f "$ENV_FILE" ] && FOUND+=("Settings|$ENV_FILE|settings")
    [ -f "$AI_ENGINEERING_LAB_CONF" ] && FOUND+=("Settings|$AI_ENGINEERING_LAB_CONF|settings")
    [ -f "$AI_ENGINEERING_LAB_SERVERS" ] && FOUND+=("Settings|$AI_ENGINEERING_LAB_SERVERS|settings")
    return 0
}

print_inventory() {
    local entry kind item stack last_stack="" label
    if [ ${#FOUND[@]} -eq 0 ]; then
        echo -e "  ${GREEN}Nothing from this project is left on this server.${NC}"
        return
    fi
    for entry in "${FOUND[@]}"; do
        IFS='|' read -r kind item stack <<< "$entry"
        if [ "$stack" != "$last_stack" ]; then
            case "$stack" in
                shared) label="Shared by the stacks" ;;
                helper) label="Other images (shared, helper or build base)" ;;
                firewall) label="Firewall (UFW) rules added by ufw-setup.sh" ;;
                settings) label="Settings (backed up before deletion; you're asked first)" ;;
                *) label="${STACK_NAMES[$stack]}" ;;
            esac
            echo
            echo -e "  ${BOLD}${label}${NC}"
            last_stack="$stack"
        fi
        printf "    %-15s %s\n" "$kind" "$item"
    done
}

print_keep() {
    echo -e "  ${BOLD}Kept${NC}"
    if runtime_chosen; then
        echo "    Docker, and the RUNTIME= record"
        echo -e "    ${DIM}To remove Docker as well: Container runtime → Remove runtime${NC}"
    fi
    command -v gum &>/dev/null && echo "    gum"
    [ -e "/var/lib/systemd/linger/${USER:-$(id -un)}" ] && echo "    Lingering for ${USER:-$(id -un)}"
    echo "    This repository ($PROJECT_DIR), including uncommitted changes"
    local d
    for d in "$(backup_dest)" "$HOME/ai-engineering-lab-backups" "$HOME"/ai-engineering-lab-reset-backup-*; do
        [ -d "$d" ] && echo "    Backups in $d"
    done
    case "$UFW_STATUS" in
        no-sudo) echo -e "    ${DIM}Firewall rules: not checked (needs sudo)${NC}" ;;
        inactive) echo -e "    ${DIM}Firewall: UFW is inactive — no rules to remove${NC}" ;;
    esac
    if [ "$level" = "full" ]; then
        echo -e "  ${RED}Full reset: ALL other ${RT_NAME} containers, images and volumes are deleted too.${NC}"
    else
        echo "    Containers, images, volumes and networks that this project didn't create"
    fi
}

# --- Show what will happen ---

query_firewall
inventory
echo
if [ "$dry_run" = true ]; then
    echo -e "  ${BOLD}Would remove:${NC}"
else
    echo -e "  ${BOLD}Will remove:${NC}"
fi
print_inventory
show_leftovers
echo
print_keep
echo

if [ "$dry_run" = true ]; then
    ui_success "Dry run — nothing was changed."
    echo "    To remove these: ./ai-engineering-lab.sh → Uninstall / Reset, or ./scripts/reset.sh"
    exit 0
fi

if [ ${#FOUND[@]} -eq 0 ] && [ ${#LEFTOVER_DEFS[@]} -eq 0 ] && [ "$level" != "full" ]; then
    ui_success "Nothing to remove — this server is already clean."
    exit 0
fi

# --- Confirmation ---

if [ "$assume_yes" != true ]; then
    if [ "$level" = "full" ]; then
        confirm_prompt="Permanently delete the items above? This cannot be undone. (--full also deletes the volumes of removed stacks.)"
    else
        confirm_prompt="Permanently delete the items above? This cannot be undone. (Volumes of removed stacks are asked about separately.)"
    fi
    if ! ui_confirm "$confirm_prompt"; then
        echo "  Aborted."
        exit 0
    fi
    echo -e "  ${YELLOW}Type RESET to confirm:${NC}"
    confirm_text=""
    if [ "$HAS_GUM" = true ]; then
        confirm_text=$(gum input --placeholder "Type RESET" --width 20) || { echo "  Aborted."; exit 0; }
    else
        read -rp "  > " confirm_text
    fi
    if [ "$confirm_text" != "RESET" ]; then
        echo "  Aborted."
        exit 0
    fi
    echo
fi

# --- Tear down stacks ---

status_timer_disable

# Leftovers first, while their definitions still say what they created.
clear_leftovers

incomplete=()   # stacks on Docker with something left
prune_failed=false   # a --full prune failed
if [ "$HAVE_RUNTIME" = true ]; then
    for stack in "${to_reset[@]}"; do
        found_here=false
        for entry in "${FOUND[@]}"; do
            [ "${entry##*|}" = "$stack" ] && { found_here=true; break; }
        done
        [ "$found_here" = true ] || continue
        destroy_stack --no-confirm "$stack" || incomplete+=("$stack")
    done

    # Only now that no stack container uses it.
    remove_shared_network || ui_warning "Couldn't remove network $AI_ENGINEERING_LAB_NETWORK"

    echo "Cleaning up remaining images..."
    for img in "${SHARED_IMAGES[@]}"; do
        # Fails (and is kept) if something else still uses it.
        engine rmi "$img" &>/dev/null && echo "  Removed image $img" || true
    done

    if [ "$level" = "full" ]; then
        # Checked again right before the wipe: it must still be Docker.
        problem=$(engine_identity_problem)
        if [ -n "$problem" ]; then
            ui_error "$(head -1 <<< "$problem")"
            echo "    $(tail -1 <<< "$problem")"
            echo "    The stacks above were removed; the full wipe was not run."
            exit 1
        fi
        echo "  Removing all Docker containers, images, volumes and networks..."
        # shellcheck disable=SC2046
        engine rm -f $(engine ps -aq) &>/dev/null || true
        engine system prune -a -f --volumes || {
            prune_msg="The system prune failed; remove what's left with docker ps -a,"
            prune_msg+=" docker image ls and docker volume ls"
            ui_warning "$prune_msg"
            prune_failed=true
        }
        # Since Docker 23 the system prune removes only anonymous volumes.
        engine volume prune -a -f || {
            prune_msg="The volume prune failed; remove what's left with docker volume ls"
            prune_msg+=" and docker volume rm"
            ui_warning "$prune_msg"
            prune_failed=true
        }
        # The full reset may have removed what the stack teardown couldn't.
        if [ ${#incomplete[@]} -gt 0 ]; then
            echo "  Checking the stacks that weren't fully removed again..."
            retry=("${incomplete[@]}")
            incomplete=()
            for stack in "${retry[@]}"; do
                destroy_stack --no-confirm "$stack" || incomplete+=("$stack")
            done
        fi
    fi

    echo
fi

# --- Firewall rules ---

if [ ${#UFW_RULES[@]} -gt 0 ]; then
    remove_fw=false
    case "$firewall_mode" in
        remove) remove_fw=true ;;
        keep) remove_fw=false ;;
        ask) ui_confirm "Also delete the ${#UFW_RULES[@]} firewall rule(s) tagged \"ai-engineering-lab:\"? (SSH stays open)" && remove_fw=true ;;
    esac
    if [ "$remove_fw" = true ]; then
        # Highest number first, so the remaining numbers don't shift.
        for r in "${UFW_RULES[@]}"; do
            sudo ufw --force delete "${r%%|*}" >/dev/null && echo "  Deleted firewall rule: ${r#*|}"
        done
        ui_success "Firewall rules removed"
    else
        ui_success "Kept the firewall rules"
    fi
    echo
fi

# --- Settings files ---

settings_files=()
[ -f "$ENV_FILE" ] && settings_files+=("$ENV_FILE")
[ -f "$AI_ENGINEERING_LAB_CONF" ] && settings_files+=("$AI_ENGINEERING_LAB_CONF")
[ -f "$AI_ENGINEERING_LAB_SERVERS" ] && settings_files+=("$AI_ENGINEERING_LAB_SERVERS")

# The server registry is a setting too, named only when there is one.
settings_extra=""
[ -f "$AI_ENGINEERING_LAB_SERVERS" ] && settings_extra=" and the server registry"
wipe_settings=false
if [ ${#settings_files[@]} -gt 0 ]; then
    case "$settings_mode" in
        wipe) wipe_settings=true ;;
        keep) wipe_settings=false ;;
        ask)
            if [ "$assume_yes" != true ] && \
               ui_confirm "Also delete .env and .ai-engineering-lab.conf${settings_extra}? (a backup is saved first)"; then
                wipe_settings=true
            fi
            ;;
    esac
fi

if [ "$wipe_settings" = true ]; then
    backup_dir="$HOME/ai-engineering-lab-reset-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup_dir"
    chmod 700 "$backup_dir"
    for f in "${settings_files[@]}"; do
        cp -p "$f" "$backup_dir/"
        rm -f "$f"
    done
    # Docker stays installed, so its record stays: RUNTIME= is cleared
    # only by removing Docker (Container runtime → Remove runtime).
    save_runtime_config
    ui_success "Settings backed up to $backup_dir and removed (kept the runtime record)"
elif [ ${#settings_files[@]} -gt 0 ]; then
    ui_success "Kept .env and .ai-engineering-lab.conf"
fi

# The server scan is only a cache of what the machine looked like.
rm -f "$AI_ENGINEERING_LAB_PROFILE"
rm -rf "${AI_ENGINEERING_LAB_SERVER_PROFILES:?}"

# --- Verify ---

echo
ui_section "What's left"
UFW_RULES_BEFORE=${#UFW_RULES[@]}
if [ "$UFW_RULES_BEFORE" -gt 0 ]; then query_firewall; fi
inventory
print_inventory
find_leftovers
show_leftovers
echo
if [ ${#incomplete[@]} -gt 0 ]; then
    ui_error "Uninstall / reset incomplete — some things couldn't be removed or checked (see the warnings above)."
    for stack in "${incomplete[@]}"; do echo "    ${STACK_NAMES[$stack]}"; done
    echo "    Fix the cause, then run ./scripts/reset.sh again."
    exit 1
fi
if [ "$prune_failed" = true ]; then
    prune_msg="Uninstall / reset complete, but the full wipe left some Docker data"
    prune_msg+=" (see the warning above)"
    ui_warning "$prune_msg"
else
    ui_success "Uninstall / reset complete"
fi
echo
ui_section "Next steps"
echo "    Reinstall from scratch:  ./ai-engineering-lab.sh"
echo
