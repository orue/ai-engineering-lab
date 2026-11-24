#!/usr/bin/env bash
# update-runtime.sh — Update or upgrade this lab's container runtime itself
# (Podman or Docker), as opposed to update.sh/upgrade.sh which handle images.
#
#   Update   apt upgrade of the runtime's packages only. Docker gets the
#            latest stable from Docker's repo; Podman gets the newest build
#            Ubuntu ships for this release (security/bug fixes).
#   Pin      Docker only: install a specific Docker Engine version.
#   Newer Podman  Ubuntu doesn't backport new Podman majors; the supported
#            way to get one is a newer Ubuntu release (upgrade-os.sh).
#
# Usage: ./scripts/update-runtime.sh [--runtime podman|docker] [--update] [--yes]
#   --runtime  Which installed runtime to update (default: the active one)
#   --update   Run the Update action without the menu
#   --yes      Don't ask for confirmation
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

action=""
assume_yes=false
target_rt=""
while [ $# -gt 0 ]; do
    case "$1" in
        --runtime) target_rt="${2:-}"; shift ;;
        --runtime=*) target_rt="${1#*=}" ;;
        --update) action="update" ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

exit_if_no_runtime "update"
ACTIVE_RT="$AI_ENGINEERING_LAB_RUNTIME"
case "$target_rt" in
    ""|"$AI_ENGINEERING_LAB_RUNTIME") ;;
    podman|docker)
        if ! runtime_installed "$target_rt"; then
            ui_error "$(runtime_name "$target_rt") isn't installed."
            exit 1
        fi
        # The inactive runtime: act as it in this process (the record stays).
        act_as_runtime "$target_rt" ;;
    *) ui_error "--runtime must be podman or docker"; exit 1 ;;
esac
# Is the runtime being updated the active one (whose stacks run)?
updating_active() { [ "$AI_ENGINEERING_LAB_RUNTIME" = "$ACTIVE_RT" ]; }

# Packages that make up the runtime (installed ones only). For Podman this
# includes the helpers it runs with, so a fix in crun/netavark lands too.
runtime_packages() {
    if is_docker; then
        installed_packages "${DOCKER_PACKAGES[@]}" docker-ce-rootless-extras
    else
        installed_packages "${PODMAN_PACKAGES[@]}" crun conmon netavark aardvark-dns \
            passt containers-common golang-github-containers-common buildah
    fi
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
    if is_docker; then
        # The inactive runtime is kept stopped (docs/CONTAINER-RUNTIME.md):
        # restart it only if it runs.
        local how=restart
        updating_active || how=try-restart
        if [ "$DOCKER_MODE" = "rootless" ]; then
            systemctl --user "$how" docker
        else
            # The package postinst normally restarts it already; make sure.
            sudo systemctl "$how" docker
        fi
        # Containers use restart: unless-stopped and come back with the daemon.
    else
        systemctl --user try-restart podman.socket 2>/dev/null || true
        local stack
        for stack in "${STACK_ORDER[@]}"; do
            if is_stack_installed "$stack"; then
                apply_stack "$stack"
            fi
        done
    fi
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
        if ! is_docker; then
            echo
            # shellcheck disable=SC1091
            echo -e "  ${DIM}Ubuntu $(. /etc/os-release && echo "$VERSION_ID") keeps the Podman version it was released with (fixes only)."
            echo -e "  For a newer Podman major, choose \"Newer Podman (upgrade Ubuntu)\".${NC}"
        fi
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
    if updating_active; then "$SCRIPT_DIR/health.sh" || true; fi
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

do_newer_podman() {
    local ver rel
    ver=$(podman --version 2>/dev/null | awk '{print $3}')
    # shellcheck disable=SC1091
    rel=$(. /etc/os-release && echo "$PRETTY_NAME")
    echo
    echo -e "  Installed: ${BOLD}Podman ${ver}${NC} on ${rel}"
    echo
    echo "  Ubuntu only backports fixes, not new Podman releases, and upstream Podman"
    echo "  publishes no Ubuntu packages. The supported way to a newer Podman is a"
    echo "  newer Ubuntu: 24.04 ships 4.9, 26.04 LTS ships 5.7."
    echo
    if ui_confirm "Open the Ubuntu upgrade script now?"; then
        "$SCRIPT_DIR/upgrade-os.sh"
    fi
}

# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

ui_header "AI-LAB — Runtime Update"
echo -e "  Runtime: ${BOLD}$(runtime_label)${NC}$(updating_active && echo " (active)" || echo " (installed, not active)")"
echo

if [ "$action" = "update" ]; then
    do_update
    exit 0
fi

OPT_UPDATE="Update $( is_docker && echo Docker || echo Podman ) (latest from apt)"
OPT_PIN="Install a specific Docker version"
OPT_PODMAN="Newer Podman (upgrade Ubuntu)"
options=("$OPT_UPDATE")
if is_docker; then
    options+=("$OPT_PIN")
else
    options+=("$OPT_PODMAN")
fi
options+=("Back")

choice=$(ui_choose "What would you like to do?" "${options[@]}") || exit 0
case "$choice" in
    "$OPT_UPDATE") do_update ;;
    "$OPT_PIN") do_pin_docker ;;
    "$OPT_PODMAN") do_newer_podman ;;
    *) exit 0 ;;
esac
