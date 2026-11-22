#!/usr/bin/env bash
# switch-runtime.sh — Move this server's lab between Podman and Docker, or
# remove a runtime that is no longer in use.
#
# Switching: back up stack volumes → tear down all stacks → remove the old
# runtime → install the new one → reinstall the same stacks → restore data.
#
# Usage: ./scripts/switch-runtime.sh [--to docker|podman] [options]
#   --to RUNTIME     Switch to this runtime (skips the menu)
#   --mode MODE      Docker only: rootful | rootless (skips that question)
#   --yes            Don't ask for confirmation
#   --no-backup      Don't back up volumes first (their data will be LOST)
#   --keep-old       Leave the old runtime installed (remove it later from the menu)
#   --purge-data     When removing Docker, also delete /var/lib/docker etc.
# Env: BACKUP_DEST — where backups go (default /mnt/backup)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

target=""
docker_mode=""
assume_yes=false
do_backup=true
keep_old=false
purge_data=false
while [ $# -gt 0 ]; do
    case "$1" in
        --to) target="${2:-}"; shift ;;
        --mode) docker_mode="${2:-}"; shift ;;
        --yes|-y) assume_yes=true ;;
        --no-backup) do_backup=false ;;
        --keep-old) keep_old=true ;;
        --purge-data) purge_data=true ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

runtime_installed() { command -v "$1" &>/dev/null; }
pretty() { [ "$1" = "docker" ] && echo "Docker" || echo "Podman"; }

confirm() {
    [ "$assume_yes" = true ] && return 0
    ui_confirm "$1"
}

# ──────────────────────────────────────────────────────────────
# Runtime removal
# ──────────────────────────────────────────────────────────────

remove_podman() {
    echo -e "${CYAN}Removing Podman...${NC}"
    systemctl --user disable --now podman.socket podman-auto-update.timer 2>/dev/null || true
    if command -v podman &>/dev/null; then
        echo "  Running podman system reset (all Podman containers, images, volumes)..."
        podman system reset --force || true
    fi

    local -a pkgs
    mapfile -t pkgs < <(installed_packages "${PODMAN_PACKAGES[@]}" podman-docker buildah)
    if [ ${#pkgs[@]} -gt 0 ]; then
        sudo apt-get purge -y "${pkgs[@]}"
        sudo apt-get autoremove --purge -y
    fi
    systemctl --user daemon-reload 2>/dev/null || true

    # .env and .homelab.conf in ~/.config/containers/systemd are kept on purpose;
    # every homelab quadlet there was already removed by reset.sh.
    ui_success "Podman removed (kept $HOMELAB_SETTINGS_DIR/.env and .homelab.conf)"
    echo
}

remove_docker() {
    local mode
    mode=$(get_config_value DOCKER_MODE 2>/dev/null || echo rootful)
    echo -e "${CYAN}Removing Docker (${mode})...${NC}"

    local wipe=$purge_data
    if [ "$wipe" != true ] && [ "$assume_yes" != true ]; then
        if ui_confirm "Also delete ALL Docker data (images, containers, volumes)?"; then
            wipe=true
        fi
    fi

    # Rootless daemon (harmless if it was never set up)
    if [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/docker.service" ]; then
        systemctl --user disable --now docker.service 2>/dev/null || true
        command -v dockerd-rootless-setuptool.sh &>/dev/null && \
            { dockerd-rootless-setuptool.sh uninstall -f 2>/dev/null || true; }
        if [ "$wipe" = true ] && [ -d "$HOME/.local/share/docker" ]; then
            # Files there are owned by subuids; rootlesskit maps them back.
            rootlesskit rm -rf "$HOME/.local/share/docker" 2>/dev/null || \
                sudo rm -rf "$HOME/.local/share/docker"
        fi
    fi

    # System daemon
    sudo systemctl disable --now docker.service docker.socket containerd.service 2>/dev/null || true

    local -a pkgs
    mapfile -t pkgs < <(installed_packages "${DOCKER_PACKAGES[@]}" "${DOCKER_ROOTLESS_PACKAGES[0]}")
    if [ ${#pkgs[@]} -gt 0 ]; then
        sudo apt-get purge -y "${pkgs[@]}"
        sudo apt-get autoremove --purge -y
    fi

    if [ "$wipe" = true ]; then
        sudo rm -rf /var/lib/docker /var/lib/containerd
        ui_success "Docker data deleted"
    else
        echo -e "  ${DIM}Docker data left in /var/lib/docker (delete it by hand if unneeded)${NC}"
    fi

    sudo rm -f "$DOCKER_APT_SOURCE" "$DOCKER_APT_KEY"
    if getent group docker | grep -qw "$USER"; then
        sudo gpasswd -d "$USER" docker >/dev/null || true
    fi
    rm -rf "$COMPOSE_DEPLOY_DIR"

    ui_success "Docker removed"
    echo
}

# ──────────────────────────────────────────────────────────────
# Switch
# ──────────────────────────────────────────────────────────────

switch_to() {
    local to="$1"
    local from="$HOMELAB_RUNTIME"

    if [ "$from" = "$to" ] && runtime_installed "$to"; then
        ui_warning "$(pretty "$to") is already this lab's runtime."
        exit 0
    fi

    # Stacks on this server under the current runtime
    local -a stacks=()
    local stack
    if runtime_installed "$from"; then
        load_config 2>/dev/null || true
        for stack in "${STACK_ORDER[@]}"; do
            if is_local_stack "$stack" && is_stack_installed "$stack"; then
                stacks+=("$stack")
            fi
        done
    fi

    # Where the backup goes
    local backup_path=""
    if [ ${#stacks[@]} -gt 0 ] && [ "$do_backup" = true ]; then
        BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
        if [ ! -d "$BACKUP_DEST" ]; then
            ui_warning "Backup destination $BACKUP_DEST does not exist."
            if [ "$assume_yes" = true ]; then
                BACKUP_DEST="$HOME/homelab-backups"
            else
                BACKUP_DEST=$(ui_input "Backup directory" "$HOME/homelab-backups")
            fi
            mkdir -p "$BACKUP_DEST"
        fi
        export BACKUP_DEST
        export TIMESTAMP
        TIMESTAMP="switch-$(date +%Y%m%d-%H%M%S)"
        backup_path="$BACKUP_DEST/homelab-containers/$TIMESTAMP"
    fi

    # --- Summary ---
    echo
    ui_section "Switch $(pretty "$from") → $(pretty "$to")"
    echo
    if [ ${#stacks[@]} -gt 0 ]; then
        echo "  Stacks to move:"
        for stack in "${stacks[@]}"; do
            echo "    • ${STACK_NAMES[$stack]}"
        done
    else
        echo "  No stacks installed — only the runtime changes."
    fi
    echo
    echo "  Steps:"
    local n=1
    if [ -n "$backup_path" ]; then
        echo "    $n. Back up volumes to $backup_path"; n=$((n + 1))
    elif [ ${#stacks[@]} -gt 0 ]; then
        echo -e "    $n. ${RED}No backup — all stack volume data will be LOST${NC}"; n=$((n + 1))
    fi
    if runtime_installed "$from"; then
        echo "    $n. Remove all homelab stacks (reset.sh)"; n=$((n + 1))
        if [ "$keep_old" = true ]; then
            echo "    $n. Keep $(pretty "$from") installed (--keep-old)"; n=$((n + 1))
        else
            if [ "$from" = "podman" ]; then
                echo "    $n. Uninstall Podman (podman system reset: ALL Podman data)"; n=$((n + 1))
            else
                echo "    $n. Uninstall Docker (asks whether to delete its data)"; n=$((n + 1))
            fi
        fi
    fi
    echo "    $n. Install $(pretty "$to")"; n=$((n + 1))
    if [ ${#stacks[@]} -gt 0 ]; then
        echo "    $n. Reinstall the stacks on $(pretty "$to")"; n=$((n + 1))
        [ -n "$backup_path" ] && echo "    $n. Restore the volume data"
    fi
    echo

    if [ "$assume_yes" != true ]; then
        if ! ui_confirm "Proceed?"; then
            echo "  Aborted."
            exit 0
        fi
        echo -e "  ${YELLOW}Type SWITCH to confirm:${NC}"
        local confirm_text=""
        if [ "$HAS_GUM" = true ]; then
            confirm_text=$(gum input --placeholder "Type SWITCH" --width 20) || { echo "  Aborted."; exit 0; }
        else
            read -rp "  > " confirm_text
        fi
        if [ "$confirm_text" != "SWITCH" ]; then
            echo "  Aborted."
            exit 0
        fi
        echo
    fi

    # If anything fails from here on, say where things stand.
    trap 'echo; ui_error "Switch stopped before finishing."; [ -n "$backup_path" ] && echo "    Your data backup is in: $backup_path"; echo "    Re-run ./scripts/switch-runtime.sh --to '"$to"' once the problem above is fixed."' ERR

    # 1. Backup
    if [ -n "$backup_path" ]; then
        echo -e "${CYAN}Backing up volumes...${NC}"
        "$SCRIPT_DIR/backup.sh" --all
        if [ ! -d "$backup_path" ]; then
            ui_error "Backup did not produce $backup_path — stopping before anything is removed."
            exit 1
        fi
        echo
    fi

    # 2. Tear down stacks on the old runtime
    if runtime_installed "$from"; then
        echo -e "${CYAN}Removing homelab stacks from $(pretty "$from")...${NC}"
        "$SCRIPT_DIR/reset.sh" --yes --keep-settings
        echo
    fi

    # 3. Remove the old runtime
    if runtime_installed "$from" && [ "$keep_old" != true ]; then
        if [ "$from" = "docker" ]; then remove_docker; else remove_podman; fi
    fi

    # 4. Install the new runtime (its setup script records RUNTIME in .homelab.conf)
    echo -e "${CYAN}Installing $(pretty "$to")...${NC}"
    if [ "$to" = "docker" ]; then
        local -a setup_args=()
        [ -n "$docker_mode" ] && setup_args+=(--mode "$docker_mode")
        [ "$assume_yes" = true ] && setup_args+=(--yes)
        "$SCRIPT_DIR/setup-docker.sh" "${setup_args[@]}"
    else
        "$SCRIPT_DIR/setup-podman.sh"
    fi
    echo

    # 5–6. Reinstall stacks and restore data (child scripts read the new RUNTIME)
    if [ ${#stacks[@]} -gt 0 ]; then
        if confirm "Reinstall ${#stacks[@]} stack(s) on $(pretty "$to") now?"; then
            for stack in "${stacks[@]}"; do
                echo -e "${CYAN}Installing ${STACK_NAMES[$stack]}...${NC}"
                "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
                echo
            done
            if [ -n "$backup_path" ]; then
                echo -e "${CYAN}Restoring volume data...${NC}"
                "$SCRIPT_DIR/restore.sh" --from "$backup_path" --all --yes
            fi
        else
            echo "  Reinstall later with ./scripts/install.sh"
            [ -n "$backup_path" ] && echo "  then restore with: BACKUP_DEST=$BACKUP_DEST ./scripts/restore.sh --from $backup_path --all"
        fi
    fi

    trap - ERR
    echo
    ui_success "This lab now runs on $(pretty "$to")"
    [ -n "$backup_path" ] && echo -e "  ${DIM}Backup kept at $backup_path${NC}"
    if [ "$keep_old" = true ] && runtime_installed "$from"; then
        echo -e "  ${DIM}$(pretty "$from") is still installed — remove it later with ./scripts/switch-runtime.sh${NC}"
    fi
    echo
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

ui_header "Homelab Containers — Container Runtime"

if [ -n "$target" ]; then
    case "$target" in
        docker|podman) switch_to "$target" ;;
        *) ui_error "--to must be docker or podman"; exit 1 ;;
    esac
    exit 0
fi

current="$HOMELAB_RUNTIME"
other="podman"; [ "$current" = "podman" ] && other="docker"

echo -e "  Current runtime: ${BOLD}$(runtime_label)${NC}"
if runtime_installed "$other"; then
    echo -e "  ${DIM}Also installed:  $(pretty "$other") (not used by the lab)${NC}"
fi
echo

options=("Switch to $(pretty "$other")")
runtime_installed "$other" && options+=("Remove $(pretty "$other")")
options+=("Back")

choice=$(ui_choose "What would you like to do?" "${options[@]}") || exit 0
case "$choice" in
    "Switch to "*) switch_to "$other" ;;
    "Remove "*)
        if confirm "Uninstall $(pretty "$other")? The lab keeps running on $(pretty "$current")."; then
            # Remove with the other runtime's view of the world
            if [ "$other" = "docker" ]; then remove_docker; else remove_podman; fi
            # Removing the other runtime must not change the recorded one
            save_runtime_config
        fi
        ;;
    *) exit 0 ;;
esac
