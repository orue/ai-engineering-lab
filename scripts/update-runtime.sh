#!/usr/bin/env bash
# update-runtime.sh — Update or upgrade this lab's container runtime itself
# (Docker), as opposed to update.sh/upgrade.sh which handle images.
#
#   Update   apt upgrade of Docker's packages only: the latest stable from
#            Docker's repo.
#   Pin      Install a specific Docker Engine version.
#
# Usage: ./scripts/update-runtime.sh [--update] [--yes]
#   --update   Run the Update action without the menu
#   --yes      Don't ask for confirmation
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

action=""
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --update) action="update" ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

exit_if_no_runtime "update"

# Packages that make up the runtime (installed ones only).
runtime_packages() {
    installed_packages "${DOCKER_PACKAGES[@]}" docker-ce-rootless-extras
}

# "pkg installed → candidate" for packages with an upgrade available
show_pending() {
    local pkg inst cand any=false
    for pkg in "$@"; do
        inst=$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true)
        cand=$(apt-cache policy "$pkg" 2>/dev/null | awk '/Candidate:/{print $2}')
        if [ -n "$cand" ] && [ "$cand" != "(none)" ] && [ "$inst" != "$cand" ]; then
            printf "    %-28s %s → %s\n" "$pkg" "$inst" "$cand"
            any=true
        fi
    done
    [ "$any" = true ]
}

restart_after_update() {
    echo "Restarting the runtime and stacks..."
    if [ "$DOCKER_MODE" = "rootless" ]; then
        systemctl --user restart docker
    else
        # The package postinst normally restarts it already; make sure.
        sudo systemctl restart docker
    fi
    # Containers use restart: unless-stopped and come back with the daemon.
    echo
}

do_update() {
    local before
    before=$(runtime_label)

    echo "Refreshing package lists..."
    sudo apt-get update -qq
    echo

    local -a pkgs
    mapfile -t pkgs < <(runtime_packages)

    # Pinned (held) packages are skipped by apt — offer to release them.
    local -a held
    mapfile -t held < <(apt-mark showhold "${pkgs[@]}" 2>/dev/null || true)
    if [ ${#held[@]} -gt 0 ]; then
        ui_warning "Held at a pinned version: ${held[*]}"
        if [ "$assume_yes" = true ] || ui_confirm "Release the hold so they can update?"; then
            sudo apt-mark unhold "${held[@]}" >/dev/null
        fi
    fi

    ui_section "Available updates"
    if ! show_pending "${pkgs[@]}"; then
        echo -e "    ${GREEN}Everything is up to date${NC} ($before)"
        return 0
    fi
    echo

    if [ "$assume_yes" != true ] && ! ui_confirm "Install these updates? Running stacks restart briefly."; then
        echo "  Cancelled."
        return 0
    fi

    sudo apt-get install -y --only-upgrade "${pkgs[@]}"
    echo
    restart_after_update

    ui_success "$before → $(runtime_label)"
    echo
    "$SCRIPT_DIR/health.sh" || true
}

do_pin_docker() {
    echo "Refreshing package lists..."
    sudo apt-get update -qq

    local -a versions
    mapfile -t versions < <(apt-cache madison docker-ce | awk '{print $3}' | head -15)
    if [ ${#versions[@]} -eq 0 ]; then
        ui_error "No docker-ce versions found in the configured repositories."
        return 1
    fi

    echo -e "  Installed: ${BOLD}$(dpkg-query -W -f='${Version}' docker-ce 2>/dev/null || echo none)${NC}"
    echo
    local ver
    ver=$(ui_choose "Install which Docker Engine version?" "${versions[@]}") || { echo "  Cancelled."; return 0; }

    if [ "$assume_yes" != true ] && ! ui_confirm "Install docker-ce $ver? Running stacks restart briefly."; then
        echo "  Cancelled."
        return 0
    fi

    sudo apt-mark unhold docker-ce docker-ce-cli >/dev/null 2>&1 || true
    sudo apt-get install -y --allow-downgrades "docker-ce=$ver" "docker-ce-cli=$ver"
    if ui_confirm "Hold Docker at this version (so apt upgrades skip it)?"; then
        sudo apt-mark hold docker-ce docker-ce-cli >/dev/null
        ui_success "docker-ce and docker-ce-cli held (Update offers to release the hold)"
    fi
    echo
    restart_after_update
    ui_success "Now running $(runtime_label)"
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

ui_header "AI-LAB — Runtime Update"
echo -e "  Runtime: ${BOLD}$(runtime_label)${NC}"
echo

if [ "$action" = "update" ]; then
    do_update
    exit 0
fi

OPT_UPDATE="Update Docker (latest from apt)"
OPT_PIN="Install a specific Docker version"
options=("$OPT_UPDATE" "$OPT_PIN" "Back")

choice=$(ui_choose "What would you like to do?" "${options[@]}") || exit 0
case "$choice" in
    "$OPT_UPDATE") do_update ;;
    "$OPT_PIN") do_pin_docker ;;
    *) exit 0 ;;
esac
