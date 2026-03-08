#!/usr/bin/env bash
# setup-podman.sh — Install Podman and configure Quadlets, systemd, and rootless mode on Ubuntu
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/lib-homelab.sh"

echo
echo -e "${BLUE}╔═══════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║     Podman Setup — Ubuntu 24.04 LTS       ║${NC}"
echo -e "${BLUE}╚═══════════════════════════════════════════╝${NC}"
echo

# --- Step 1: Check OS ---

echo -e "${CYAN}[1/9] Checking OS...${NC}"

if [ -f /etc/os-release ]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    if [ "${ID:-}" = "ubuntu" ] && [[ "${VERSION_ID:-}" == 24.04* ]]; then
        echo -e "  ${GREEN}✓${NC} Ubuntu ${VERSION_ID} detected"
    else
        echo -e "  ${RED}✗${NC} Expected Ubuntu 24.04, found ${PRETTY_NAME:-unknown}"
        echo "    This script is designed for Ubuntu 24.04 LTS."
        exit 1
    fi
else
    echo -e "  ${RED}✗${NC} /etc/os-release not found"
    exit 1
fi
echo

# --- Step 2: Install Podman ---

echo -e "${CYAN}[2/9] Installing Podman...${NC}"

if command -v podman &>/dev/null; then
    ver=$(podman --version | awk '{print $3}')
    echo -e "  ${GREEN}✓${NC} Podman $ver already installed"
else
    echo "  Installing podman from Ubuntu repository..."
    sudo apt update
    sudo apt install -y podman
    ver=$(podman --version | awk '{print $3}')
    echo -e "  ${GREEN}✓${NC} Podman $ver installed"
fi
echo

# --- Step 3: Enable rootless mode ---

echo -e "${CYAN}[3/9] Configuring rootless mode...${NC}"

subuid_ok=true
subgid_ok=true

if grep -q "^${USER}:" /etc/subuid 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} subuid entry exists for $USER"
else
    subuid_ok=false
fi

if grep -q "^${USER}:" /etc/subgid 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} subgid entry exists for $USER"
else
    subgid_ok=false
fi

if [ "$subuid_ok" = false ] || [ "$subgid_ok" = false ]; then
    echo "  Adding subuid/subgid mappings..."
    sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$USER"
    echo -e "  ${GREEN}✓${NC} subuid/subgid mappings added"
fi
echo

# --- Step 4: Enable lingering ---

echo -e "${CYAN}[4/9] Enabling user lingering...${NC}"

if loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    echo -e "  ${GREEN}✓${NC} Lingering already enabled"
else
    sudo loginctl enable-linger "$USER"
    echo -e "  ${GREEN}✓${NC} Lingering enabled"
fi
echo

# --- Step 5: Enable Podman socket ---

echo -e "${CYAN}[5/9] Enabling Podman socket...${NC}"

if systemctl --user is-active podman.socket &>/dev/null; then
    echo -e "  ${GREEN}✓${NC} Podman socket already active"
else
    systemctl --user enable --now podman.socket
    echo -e "  ${GREEN}✓${NC} Podman socket enabled and started"
fi
echo

# --- Step 6: Verify Quadlet support ---

echo -e "${CYAN}[6/9] Verifying Quadlet support...${NC}"

quadlet_path="/usr/libexec/podman/quadlet"
if [ -x "$quadlet_path" ]; then
    echo -e "  ${GREEN}✓${NC} Quadlet generator found at $quadlet_path"
else
    echo -e "  ${RED}✗${NC} Quadlet generator not found at $quadlet_path"
    echo "    Quadlet support requires Podman 4.4+."
    exit 1
fi

quadlet_dir="$HOME/.config/containers/systemd"
if [ -d "$quadlet_dir" ]; then
    echo -e "  ${GREEN}✓${NC} Quadlet directory exists"
else
    mkdir -p "$quadlet_dir"
    echo -e "  ${GREEN}✓${NC} Created $quadlet_dir"
fi
echo

# --- Step 7: Enable auto-update timer ---

echo -e "${CYAN}[7/9] Enabling auto-update timer...${NC}"

if systemctl --user is-active podman-auto-update.timer &>/dev/null; then
    echo -e "  ${GREEN}✓${NC} Auto-update timer already active"
else
    systemctl --user enable --now podman-auto-update.timer
    echo -e "  ${GREEN}✓${NC} Auto-update timer enabled and started"
fi
echo -e "  ${DIM}Containers with AutoUpdate=registry will be checked daily${NC}"
echo

# --- Step 8: Install gum (optional) ---

echo -e "${CYAN}[8/9] Installing gum (optional UI enhancement)...${NC}"

if command -v gum &>/dev/null; then
    ver=$(gum --version 2>/dev/null || echo "unknown")
    echo -e "  ${GREEN}✓${NC} gum $ver already installed"
else
    echo -e "  ${DIM}gum provides enhanced menus, spinners, and styled output${NC}"
    read -rp "  Install gum? (y/N) " install_gum
    if [[ "$install_gum" =~ ^[Yy] ]]; then
        echo "  Adding Charm repository..."
        sudo mkdir -p /etc/apt/keyrings
        curl -fsSL https://repo.charm.sh/apt/gpg.key | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg 2>/dev/null
        echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | sudo tee /etc/apt/sources.list.d/charm.list >/dev/null
        sudo apt update -qq
        sudo apt install -y gum
        echo -e "  ${GREEN}✓${NC} gum installed"
    else
        echo -e "  ${DIM}Skipped — scripts will use standard bash menus${NC}"
    fi
fi
echo

# --- Step 9: Test installation ---

echo -e "${CYAN}[9/9] Testing installation...${NC}"
echo "  Running: podman run --rm docker.io/library/hello-world"
echo

if podman run --rm docker.io/library/hello-world; then
    echo
    echo -e "  ${GREEN}✓${NC} Test passed"
else
    echo
    echo -e "  ${RED}✗${NC} Test failed — check the output above"
    exit 1
fi

echo
echo -e "${GREEN}Podman setup complete!${NC}"
echo
echo "Next steps:"
echo "  1. Copy and edit the environment file:"
echo "     cp .env.example ~/.config/containers/systemd/.env"
echo "  2. Run the interactive installer:"
echo "     ./scripts/install.sh"
