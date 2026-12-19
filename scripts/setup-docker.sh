#!/usr/bin/env bash
# setup-docker.sh — Install Docker Engine from Docker's official apt repository
# (rootful or rootless). The first runtime set up becomes the lab's active
# runtime; when Podman is already active, Docker is only installed (make it
# active with ./ai-engineering-lab.sh → Container runtime → Switch active runtime).
#
# Usage: ./scripts/setup-docker.sh [--mode rootful|rootless] [--yes]
#   --mode   Skip the rootful/rootless question
#   --yes    Accept defaults for the optional questions (docker group, gum)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

mode=""
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --mode) mode="${2:-}"; shift ;;
        --mode=*) mode="${1#*=}" ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done
case "$mode" in
    ""|rootful|rootless) ;;
    *) ui_error "--mode must be rootful or rootless"; exit 1 ;;
esac

ui_header "Docker Setup — Ubuntu"

# --- Step 1: Check OS ---

echo -e "${CYAN}[1/8] Checking OS...${NC}"
check_supported_os
refuse_docker_mode_change "$mode"
# Re-running setup keeps the recorded mode.
if [ -z "$mode" ] && [ -n "$_RECORDED_DOCKER_MODE" ] && runtime_installed docker; then mode="$_RECORDED_DOCKER_MODE"; fi
if [ "$AI_ENGINEERING_LAB_RUNTIME" = podman ]; then
    echo -e "  ${DIM}Podman is the active runtime and stays active; Docker is installed alongside it.${NC}"
fi
# podman-docker (Podman's `docker` command) conflicts with docker-ce-cli. It
# belongs to Podman, so it isn't removed here.
if [ -n "$(installed_packages podman-docker)" ]; then
    ui_error "The podman-docker package is installed; it provides a \`docker\` command that conflicts with Docker Engine."
    echo "    It belongs to Podman, so this setup won't remove it. Remove it yourself, then run this again:"
    echo "      sudo apt remove podman-docker"
    exit 1
fi
echo

# --- Step 2: Choose mode ---

echo -e "${CYAN}[2/8] Choosing Docker mode...${NC}"
MODE_ROOTFUL="Rootful — system daemon (Docker's default, simplest, most compatible)"
MODE_ROOTLESS="Rootless — per-user daemon like Podman (safer, a few limitations)"
if [ -z "$mode" ]; then
    choice=$(ui_choose "Run Docker rootful or rootless?" "$MODE_ROOTFUL" "$MODE_ROOTLESS") || { echo "  Cancelled."; exit 0; }
    case "$choice" in
        "$MODE_ROOTLESS") mode="rootless" ;;
        *) mode="rootful" ;;
    esac
fi
ui_success "Mode: $mode"
echo

# --- Step 3: Remove conflicting packages ---

echo -e "${CYAN}[3/8] Removing conflicting packages...${NC}"
mapfile -t conflicts < <(installed_packages "${DOCKER_CONFLICT_PACKAGES[@]}")
if [ ${#conflicts[@]} -gt 0 ]; then
    echo "  Removing: ${conflicts[*]}"
    sudo apt-get remove -y "${conflicts[@]}"
    ui_success "Conflicting packages removed"
else
    ui_success "None installed"
fi
echo

# --- Step 4: Add Docker's apt repository ---

echo -e "${CYAN}[4/8] Adding Docker's apt repository...${NC}"
sudo apt-get update -qq
sudo apt-get install -y ca-certificates curl
write_docker_apt_source
sudo apt-get update -qq
echo

# --- Step 5: Install Docker Engine ---

echo -e "${CYAN}[5/8] Installing Docker Engine...${NC}"
# The docker-ce package creates the docker group; note whether it was
# already there so an uninstall removes it only if Docker added it.
if [ -z "$(get_state DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB 2>/dev/null || true)" ]; then
    if getent group docker >/dev/null; then
        set_state DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB no
    else
        set_state DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB yes
    fi
fi
pkgs=("${DOCKER_PACKAGES[@]}")
[ "$mode" = "rootless" ] && pkgs+=("${DOCKER_ROOTLESS_PACKAGES[@]}")
sudo apt-get install -y "${pkgs[@]}"
ui_success "$(docker --version)"
echo

# --- Step 6: Configure the chosen mode ---

echo -e "${CYAN}[6/8] Configuring ${mode} mode...${NC}"
if [ "$mode" = "rootful" ]; then
    sudo systemctl enable --now docker.service containerd.service
    ui_success "docker.service enabled and started"

    # Capture first: grep -q exits at the first match and id would get SIGPIPE.
    user_groups=$(id -nG "$USER") || user_groups=""
    if grep -qw docker <<< "$user_groups"; then
        ui_success "$USER is already in the docker group"
    else
        echo -e "  ${YELLOW}Note:${NC} members of the docker group effectively have root on this host."
        echo "  Without it, the lab scripts call docker through sudo."
        if [ "$assume_yes" = true ] || ui_confirm "Add $USER to the docker group?"; then
            sudo usermod -aG docker "$USER"
            set_state DOCKER_GROUP_USER_ADDED_BY_AI_ENGINEERING_LAB yes
            ui_success "Added $USER to the docker group (takes effect at next login)"
        fi
    fi
else
    # subuid/subgid ranges (shared with rootless Podman)
    if ! grep -q "^${USER}:" /etc/subuid 2>/dev/null || ! grep -q "^${USER}:" /etc/subgid 2>/dev/null; then
        sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$USER"
        # Recorded for information only: an uninstall never touches /etc/subuid.
        set_state SUBIDS_ADDED_BY_AI_ENGINEERING_LAB yes
        ui_success "subuid/subgid mappings added"
    else
        ui_success "subuid/subgid mappings exist"
    fi

    # Ubuntu 24.04+ restricts unprivileged user namespaces through AppArmor;
    # rootlesskit needs a profile that allows them (per Docker's rootless docs).
    if [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null || echo 0)" = "1" ] && \
       ! grep -rqs "rootlesskit" /etc/apparmor.d/; then
        rk_path="$(command -v rootlesskit || echo /usr/bin/rootlesskit)"
        rk_profile="/etc/apparmor.d/$(echo "$rk_path" | sed -e 's@^/@@' -e 's@/@.@g')"
        printf 'abi <abi/4.0>,\ninclude <tunables/global>\n\n"%s" flags=(unconfined) {\n  userns,\n\n  include if exists <local/%s>\n}\n' \
            "$rk_path" "$(basename "$rk_profile")" | sudo tee "$rk_profile" >/dev/null
        sudo systemctl reload apparmor
        set_state APPARMOR_PROFILE_BY_AI_ENGINEERING_LAB "$rk_profile"
        ui_success "AppArmor profile added for rootlesskit ($rk_profile)"
    fi

    # The system daemon isn't used in rootless mode.
    sudo systemctl disable --now docker.service docker.socket 2>/dev/null || true
    sudo rm -f /var/run/docker.sock

    linger_info=$(loginctl show-user "$USER" 2>/dev/null) || linger_info=""
    if [[ $linger_info != *"Linger=yes"* ]]; then
        sudo loginctl enable-linger "$USER"
        set_state LINGER_ENABLED_BY_AI_ENGINEERING_LAB yes
    fi
    ui_success "Lingering enabled"

    dockerd-rootless-setuptool.sh install
    systemctl --user enable --now docker
    ui_success "Rootless docker.service (user) enabled and started"
fi
echo

# --- Step 7: Record the runtime ---

echo -e "${CYAN}[7/8] Recording runtime in $(basename "$AI_ENGINEERING_LAB_CONF")...${NC}"
mkdir -p "$AI_ENGINEERING_LAB_SETTINGS_DIR"
record_runtime_setup docker "$mode"
if is_docker; then
    ui_success "RUNTIME=docker (active), DOCKER_MODE=$mode"
else
    ui_success "DOCKER_MODE=$mode — $(runtime_name "$AI_ENGINEERING_LAB_RUNTIME") stays the active runtime"
fi
# The test below runs Docker, whichever runtime is active.
act_as_runtime docker
echo

# Optional: gum
if ! command -v gum &>/dev/null && [ "$assume_yes" != true ]; then
    echo -e "  ${DIM}gum provides enhanced menus, spinners, and styled output${NC}"
    if ui_confirm "Install gum?"; then
        "$SCRIPT_DIR/install-gum.sh"
    fi
    echo
fi

# --- Step 8: Test ---

echo -e "${CYAN}[8/8] Testing installation...${NC}"
echo "  Running: docker run --rm hello-world"
echo
if engine run --rm docker.io/library/hello-world; then
    echo
    ui_success "Test passed"
else
    echo
    ui_error "Test failed — check the output above"
    exit 1
fi

# Only the active runtime runs (docs/CONTAINER-RUNTIME.md): a second runtime
# stays stopped and disabled at boot until a switch makes it active.
if [ "$(_saved_runtime)" != docker ]; then
    echo
    if sleep_runtime docker; then
        ui_success "Docker is stopped and disabled at boot until you switch to it"
    else
        ui_warning "Couldn't stop Docker. Stop it: $(runtime_stop_hint docker)"
    fi
fi

echo
ui_success "Docker setup complete!"
echo
echo "Next steps:"
# Capture first: grep -q exits at the first match and id would get SIGPIPE.
session_groups=$(id -nG) || session_groups=""
user_groups=$(id -nG "$USER") || user_groups=""
if [ "$mode" = "rootless" ]; then
    echo "  • For interactive docker commands, add this to ~/.bashrc:"
    echo "      export DOCKER_HOST=unix://\$XDG_RUNTIME_DIR/docker.sock"
    echo "    (the lab scripts set it themselves)"
elif ! grep -qw docker <<< "$session_groups" && grep -qw docker <<< "$user_groups"; then
    echo "  • Log out and back in so the docker group takes effect (until then the"
    echo "    lab scripts use sudo for docker)."
fi
if [ ! -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
    echo "  • Copy and edit the environment file:"
    echo "      cp .env.example $AI_ENGINEERING_LAB_ENV_FILE"
fi
if [ "$(_saved_runtime)" = docker ]; then
    echo "  • Install stacks: ./ai-engineering-lab.sh"
else
    echo "  • Make Docker the active runtime: ./ai-engineering-lab.sh → Container runtime → Switch active runtime"
fi
