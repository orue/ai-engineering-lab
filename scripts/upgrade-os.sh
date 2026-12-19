#!/usr/bin/env bash
# upgrade-os.sh — Upgrade this server to a newer Ubuntu release with
# do-release-upgrade, keeping the lab's runtime and stacks working.
#
#   Latest LTS       Prompt=lts    (e.g. 24.04 → 26.04)
#   Latest release   Prompt=normal (may take several upgrade + reboot rounds)
#
# Run it once to upgrade; after the reboot, run it again to finish: it fixes
# Docker's apt repo for the new release, updates the runtime, restarts the
# stacks and checks their health.
#
# Usage: ./scripts/upgrade-os.sh [--lts | --latest]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

target=""
while [ $# -gt 0 ]; do
    case "$1" in
        --lts) target="lts" ;;
        --latest) target="normal" ;;
        -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

RELEASE_UPGRADES="/etc/update-manager/release-upgrades"
MIN_FREE_GB=5

# shellcheck disable=SC1091
os_pretty() { (source /etc/os-release && echo "$PRETTY_NAME"); }

# Stacks installed on this server
installed_stacks() {
    local stack
    load_config 2>/dev/null || true
    for stack in "${STACK_ORDER[@]}"; do
        if is_local_stack "$stack" && is_stack_installed "$stack"; then
            echo "$stack"
        fi
    done
}

stop_stacks() {
    local stack svc
    local -a svcs
    for stack in "$@"; do
        echo "  Stopping ${STACK_NAMES[$stack]}..."
        if is_docker; then
            compose_cmd "$stack" stop >/dev/null 2>&1 || true
        else
            IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
            for svc in "${svcs[@]}"; do
                systemctl --user stop "$svc" 2>/dev/null || true
            done
        fi
    done
}

# Text of the release do-release-upgrade would offer next ("" if none).
next_release() {
    do-release-upgrade -c 2>/dev/null | grep -oE "New release '[^']+'" | head -1 || true
}

# ──────────────────────────────────────────────────────────────
# Phase 2: after the reboot into the new release
# ──────────────────────────────────────────────────────────────

# Is UFW on? Capture the output first: grep -q exits at the first match and
# ufw would get SIGPIPE, failing the pipeline under pipefail.
ufw_active() {
    local ufw_out
    ufw_out=$(sudo ufw status 2>/dev/null) || ufw_out=""
    [[ $ufw_out == *"Status: active"* ]]
}

finish_upgrade() {
    local from="$1"
    local now
    now=$(os_codename)
    if [ -f /var/run/reboot-required ]; then
        ui_warning "The new release is installed but not booted yet."
        echo "    Reboot (sudo reboot), then run ./scripts/upgrade-os.sh again."
        exit 0
    fi
    ui_success "Upgraded from '${from}' to '${now}' — $(os_pretty)"
    echo

    # do-release-upgrade disables third-party sources (Docker's included).
    if runtime_chosen && runtime_installed docker; then
        echo -e "${CYAN}Re-enabling Docker's apt repository...${NC}"
        write_docker_apt_source
        echo
    fi

    if ! runtime_chosen; then
        :   # no runtime set up for this project; nothing to update
    else
        local rt
        for rt in podman docker; do
            runtime_installed "$rt" || continue
            echo -e "${CYAN}Updating $(runtime_name "$rt")...${NC}"
            "$SCRIPT_DIR/update-runtime.sh" --runtime "$rt" --update --yes \
                || ui_warning "$(runtime_name "$rt") update reported a problem — check above"
            echo
        done
        if ! runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; then
            ui_warning "$(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") (the active runtime) is no longer installed — reinstall it with ./scripts/setup-${AI_ENGINEERING_LAB_RUNTIME}.sh"
        fi
    fi

    if [ "$(get_config_value OS_UPGRADE_UFW_1022 2>/dev/null || true)" = "true" ]; then
        sudo ufw delete allow 1022/tcp >/dev/null 2>&1 || true
        ui_success "Closed the temporary SSH fallback port 1022"
    fi

    # Stacks were stopped before the upgrade; bring them back.
    local -a stacks
    mapfile -t stacks < <(installed_stacks)
    if [ ${#stacks[@]} -gt 0 ]; then
        echo -e "${CYAN}Starting stacks...${NC}"
        local stack
        for stack in "${stacks[@]}"; do
            start_stack "$stack" || ui_warning "Could not start ${STACK_NAMES[$stack]}"
        done
        echo
        "$SCRIPT_DIR/health.sh" || true
    fi

    local mode
    mode=$(get_config_value OS_UPGRADE_TARGET 2>/dev/null || echo lts)
    unset_config_value OS_UPGRADE_FROM
    unset_config_value OS_UPGRADE_UFW_1022

    if [ "$mode" = "normal" ]; then
        local next
        next=$(next_release)
        if [ -n "$next" ]; then
            echo
            ui_warning "${next} is also available. Run ./scripts/upgrade-os.sh --latest again to continue."
            return
        fi
    fi
    unset_config_value OS_UPGRADE_TARGET
    echo
    ui_success "OS upgrade complete"
}

# ──────────────────────────────────────────────────────────────
# Phase 1: upgrade
# ──────────────────────────────────────────────────────────────

start_upgrade() {
    echo -e "  Current release: ${BOLD}$(os_pretty)${NC}"
    local rt_label
    rt_label=$(runtime_label)
    echo -e "  Runtime:         ${BOLD}${rt_label:-none set up}${NC}"
    echo

    if [ -z "$target" ]; then
        local OPT_LTS="Latest LTS release (recommended for servers)"
        local OPT_ALL="Latest release, including interim (9-month support)"
        local choice
        choice=$(ui_choose "Upgrade to which release?" "$OPT_LTS" "$OPT_ALL") || { echo "  Cancelled."; exit 0; }
        if [ "$choice" = "$OPT_ALL" ]; then target="normal"; else target="lts"; fi
    fi

    # do-release-upgrade comes from update-manager-core
    if ! command -v do-release-upgrade &>/dev/null; then
        sudo apt-get install -y update-manager-core
    fi
    if [ -f "$RELEASE_UPGRADES" ]; then
        sudo sed -i "s/^Prompt=.*/Prompt=${target}/" "$RELEASE_UPGRADES"
    else
        printf '[DEFAULT]\nPrompt=%s\n' "$target" | sudo tee "$RELEASE_UPGRADES" >/dev/null
    fi

    echo "Checking for a new release..."
    local next
    next=$(next_release)
    if [ -z "$next" ]; then
        ui_success "No newer $([ "$target" = lts ] && echo "LTS " || echo "")release is available — $(os_pretty) is current."
        exit 0
    fi
    ui_success "${next} is available"
    echo

    # --- Preflight ---
    local free_gb
    free_gb=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
    if [ "${free_gb:-0}" -lt "$MIN_FREE_GB" ]; then
        ui_error "Only ${free_gb}G free on / — need at least ${MIN_FREE_GB}G."
        exit 1
    fi
    ui_success "${free_gb}G free on /"

    if [ -f /var/run/reboot-required ]; then
        ui_error "A reboot is pending. Reboot first, then run this script again."
        exit 1
    fi

    local -a stacks
    mapfile -t stacks < <(installed_stacks)

    echo
    echo -e "  ${RED}╔══════════════════════════════════════════════╗${NC}"
    echo -e "  ${RED}║  A release upgrade cannot be undone.         ║${NC}"
    echo -e "  ${RED}║  Back up anything important first.          ║${NC}"
    echo -e "  ${RED}╚══════════════════════════════════════════════╝${NC}"
    echo
    echo "  This will:"
    echo "    1. Offer a backup of stack volumes"
    echo "    2. Fully upgrade the current release (apt full-upgrade)"
    echo "    3. Stop ${#stacks[@]} stack(s)"
    echo "    4. Run do-release-upgrade (interactive — answer its prompts, then reboot)"
    echo "    5. After the reboot, run this script again to finish"
    echo
    if ! ui_confirm "Start the upgrade?"; then
        echo "  Aborted."
        exit 0
    fi
    echo -e "  ${YELLOW}Type UPGRADE to confirm:${NC}"
    local confirm_text=""
    if [ "$HAS_GUM" = true ]; then
        confirm_text=$(gum input --placeholder "Type UPGRADE" --width 20) || { echo "  Aborted."; exit 0; }
    else
        read -rp "  > " confirm_text
    fi
    [ "$confirm_text" = "UPGRADE" ] || { echo "  Aborted."; exit 0; }
    echo

    # 1. Backup
    if [ ${#stacks[@]} -gt 0 ] && ui_confirm "Back up all stack volumes first?" "Yes"; then
        "$SCRIPT_DIR/backup.sh" --all
        echo
    fi

    # 2. Bring the current release fully up to date
    echo -e "${CYAN}Upgrading current packages...${NC}"
    sudo apt-get update
    sudo apt-get full-upgrade -y
    echo
    if [ -f /var/run/reboot-required ]; then
        ui_warning "These updates need a reboot before the release upgrade."
        echo "    Reboot (sudo reboot), then run ./scripts/upgrade-os.sh again."
        exit 0
    fi

    # SSH safety net: do-release-upgrade starts a fallback sshd on port 1022.
    if [ -n "${SSH_CONNECTION:-}" ] && command -v ufw &>/dev/null && \
       ufw_active; then
        echo "  You're connected over SSH. do-release-upgrade starts a backup sshd on"
        echo "  port 1022 in case the main one drops during the upgrade."
        if ui_confirm "Temporarily allow port 1022/tcp in UFW?" "Yes"; then
            sudo ufw allow 1022/tcp >/dev/null
            set_config_value OS_UPGRADE_UFW_1022 true
            ui_success "Port 1022 open (closed again when this script finishes)"
        fi
        echo
    fi

    # 3. Stop stacks
    if [ ${#stacks[@]} -gt 0 ]; then
        echo -e "${CYAN}Stopping stacks...${NC}"
        stop_stacks "${stacks[@]}"
        echo
    fi

    # Remember where we came from so the next run knows to finish up.
    set_config_value OS_UPGRADE_FROM "$(os_codename)"
    set_config_value OS_UPGRADE_TARGET "$target"

    # 4. Release upgrade
    echo -e "${CYAN}Running do-release-upgrade...${NC}"
    echo
    if ! sudo do-release-upgrade; then
        ui_error "do-release-upgrade did not complete."
        echo "    Fix the problem it reported and run this script again."
        exit 1
    fi

    echo
    if [ "$(os_codename)" != "$(get_config_value OS_UPGRADE_FROM)" ] || [ -f /var/run/reboot-required ]; then
        ui_success "Release upgrade installed."
        echo "    Reboot now (sudo reboot), then run ./scripts/upgrade-os.sh to finish."
    else
        ui_warning "The release did not change (upgrade cancelled?). Restarting stacks..."
        unset_config_value OS_UPGRADE_FROM
        unset_config_value OS_UPGRADE_TARGET
        local stack
        for stack in "${stacks[@]}"; do
            start_stack "$stack" || ui_warning "Could not start ${STACK_NAMES[$stack]}"
        done
    fi
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

ui_header "AI-LAB — Ubuntu Release Upgrade"

# shellcheck disable=SC1091
if ! (source /etc/os-release 2>/dev/null && [ "${ID:-}" = "ubuntu" ]); then
    ui_error "This script only upgrades Ubuntu."
    exit 1
fi

upgrade_from=$(get_config_value OS_UPGRADE_FROM 2>/dev/null || true)
if [ -n "$upgrade_from" ] && [ "$upgrade_from" != "$(os_codename)" ]; then
    finish_upgrade "$upgrade_from"
else
    start_upgrade
fi
