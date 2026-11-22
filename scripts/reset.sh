#!/usr/bin/env bash
# reset.sh — Reset the lab: tear down every homelab stack on this server so it
# can be reinstalled from scratch. Optionally wipes all runtime data and the
# .env / .homelab.conf settings files.
#
# Usage: ./scripts/reset.sh [--full] [--yes] [--wipe-settings | --keep-settings]
#   --full            Also wipe ALL runtime data (podman system reset, or
#                     docker system prune -a --volumes), not just homelab stacks
#   --yes             Skip the level menu and confirmations (defaults to the
#                     homelab-only reset unless --full is given)
#   --wipe-settings   Back up, then delete .env and .homelab.conf
#   --keep-settings   Keep .env and .homelab.conf (don't ask)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QUADLET_DIR="$HOME/.config/containers/systemd"
ENV_FILE="$QUADLET_DIR/.env"

source "$SCRIPT_DIR/lib-homelab.sh"

RT_NAME="Podman"; is_docker && RT_NAME="Docker"
LEVEL_HOMELAB="Homelab reset — remove all homelab stacks (keeps other ${RT_NAME} data)"
LEVEL_FULL="Full ${RT_NAME} reset — homelab stacks + all ${RT_NAME} data (deletes EVERYTHING)"

level=""
assume_yes=false
settings_mode="ask"   # ask | wipe | keep

while [ $# -gt 0 ]; do
    case "$1" in
        --full) level="full" ;;
        --yes|-y) assume_yes=true ;;
        --wipe-settings) settings_mode="wipe" ;;
        --keep-settings) settings_mode="keep" ;;
        -h|--help)
            sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

ui_header "Homelab Containers — Lab Reset"

if ! command -v "$HOMELAB_RUNTIME" &>/dev/null; then
    ui_error "$HOMELAB_RUNTIME is not installed."
    exit 1
fi

load_config 2>/dev/null || true

# --- Choose reset level ---

if [ -z "$level" ]; then
    if [ "$assume_yes" = true ]; then
        level="homelab"
    else
        choice=$(ui_choose "How far should the reset go?" "$LEVEL_HOMELAB" "$LEVEL_FULL") || { echo "  Cancelled."; exit 0; }
        case "$choice" in
            "$LEVEL_FULL") level="full" ;;
            *) level="homelab" ;;
        esac
    fi
fi

# --- Stacks to reset (all known stacks, installed or not) ---

to_reset=()
for stack in "${STACK_ORDER[@]}"; do
    if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
        to_reset+=("$stack")
    fi
done

# --- Warning + confirmation ---

echo
if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
    echo -e "  ${CYAN}Multi-server mode: resetting stacks assigned to this server (${THIS_SERVER}).${NC}"
    echo
fi
echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
echo -e "  ${RED}║  LAB RESET — this will permanently delete:  ║${NC}"
for stack in "${to_reset[@]}"; do
    printf "  ${RED}║${NC}    ${BOLD}%-40s${NC}${RED}║${NC}\n" "${STACK_NAMES[$stack]}"
done
printf "  ${RED}║${NC}  %-44s${RED}║${NC}\n" "+ their volumes, images, networks, configs"
if [ "$level" = "full" ]; then
    printf "  ${RED}║${NC}  ${BOLD}%-44s${NC}${RED}║${NC}\n" "+ ALL other ${RT_NAME} containers/images/volumes"
fi
echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
echo

if [ "$assume_yes" != true ]; then
    if ! ui_confirm "Permanently delete all of this? This cannot be undone."; then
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

for stack in "${to_reset[@]}"; do
    destroy_stack --no-confirm "$stack"
done

# --- Leftovers ---

echo "Cleaning up leftovers..."
for img in "${HELPER_IMAGES[@]}"; do
    engine rmi "$img" &>/dev/null && echo "  Removed helper image $img" || true
done
engine network prune -f &>/dev/null || true
engine image prune -f &>/dev/null || true

if [ "$level" = "full" ]; then
    if is_docker; then
        echo "  Removing all Docker containers, images, volumes and networks..."
        # shellcheck disable=SC2046
        engine rm -f $(engine ps -aq) &>/dev/null || true
        engine system prune -a -f --volumes
    else
        echo "  Running podman system reset..."
        podman system reset --force
    fi
fi

if ! is_docker; then
    systemctl --user daemon-reload
    systemctl --user reset-failed 2>/dev/null || true
fi
echo

# --- Settings files ---

settings_files=()
[ -f "$ENV_FILE" ] && settings_files+=("$ENV_FILE")
[ -f "$HOMELAB_CONF" ] && settings_files+=("$HOMELAB_CONF")

wipe_settings=false
if [ ${#settings_files[@]} -gt 0 ]; then
    case "$settings_mode" in
        wipe) wipe_settings=true ;;
        keep) wipe_settings=false ;;
        ask)
            if [ "$assume_yes" != true ] && \
               ui_confirm "Also delete .env and .homelab.conf? (a backup is saved first)"; then
                wipe_settings=true
            fi
            ;;
    esac
fi

if [ "$wipe_settings" = true ]; then
    backup_dir="$HOME/homelab-reset-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup_dir"
    chmod 700 "$backup_dir"
    for f in "${settings_files[@]}"; do
        cp -p "$f" "$backup_dir/"
        rm -f "$f"
    done
    ui_success "Settings backed up to $backup_dir and removed"
elif [ ${#settings_files[@]} -gt 0 ]; then
    ui_success "Kept .env and .homelab.conf"
fi

# --- Summary ---

echo
ui_success "Lab reset complete"
echo
ui_section "Next steps"
if [ "$wipe_settings" = true ]; then
    echo "    1. Recreate settings:  cp .env.example $ENV_FILE  (then edit it)"
    echo "       Multi-server only:  ./scripts/setup-servers.sh"
    echo "    2. Reinstall stacks:   ./scripts/install.sh"
else
    echo "    Reinstall stacks:      ./scripts/install.sh"
fi
echo -e "    ${DIM}UFW rules were left untouched — manage them with ./scripts/ufw-setup.sh${NC}"
echo
