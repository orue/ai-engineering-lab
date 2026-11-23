#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true

ui_header "Gum Installer"

# Check if already installed
if command -v gum &>/dev/null; then
    local_ver=$(gum --version 2>/dev/null || echo "unknown")
    echo -e "  ${GREEN}●${NC} gum is already installed (${local_ver})"
    echo
    if ! ui_confirm "Reinstall/upgrade gum?"; then
        exit 0
    fi
fi

echo "  Gum provides enhanced terminal UI (menus, spinners, tables)."
echo "  All scripts work without it — gum is optional."
echo

# Detect OS
if [ ! -f /etc/os-release ]; then
    ui_error "Cannot detect OS. Install gum manually:"
    echo "  https://github.com/charmbracelet/gum#installation"
    exit 1
fi

# shellcheck disable=SC1091
. /etc/os-release

case "${ID:-}" in
    ubuntu|debian|pop|linuxmint)
        echo "  Installing gum via Charm apt repository..."
        echo
        sudo mkdir -p /etc/apt/keyrings
        curl -fsSL https://repo.charm.sh/apt/gpg.key \
            | sudo gpg --dearmor -o /etc/apt/keyrings/charm.gpg 2>/dev/null || true
        echo "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" \
            | sudo tee /etc/apt/sources.list.d/charm.list > /dev/null
        sudo apt-get update -qq
        sudo apt-get install -y gum
        ;;
    fedora|rhel|centos|rocky|alma)
        echo "  Installing gum via Charm yum repository..."
        echo
        echo '[charm]
name=Charm
baseurl=https://repo.charm.sh/yum/
enabled=1
gpgcheck=1
gpgkey=https://repo.charm.sh/yum/gpg.key' | sudo tee /etc/yum.repos.d/charm.repo > /dev/null
        sudo yum install -y gum || sudo dnf install -y gum
        ;;
    arch|manjaro)
        echo "  Installing gum via pacman..."
        echo
        sudo pacman -S --noconfirm gum
        ;;
    *)
        ui_error "Unsupported OS: ${ID:-unknown}"
        echo "  Install gum manually:"
        echo "  https://github.com/charmbracelet/gum#installation"
        exit 1
        ;;
esac

echo
if command -v gum &>/dev/null; then
    local_ver=$(gum --version 2>/dev/null || echo "unknown")
    ui_success "gum installed (${local_ver})"
    echo "  Terminal UI enhancements are now active in all scripts."
else
    ui_error "gum installation failed"
    echo "  Try installing manually:"
    echo "  https://github.com/charmbracelet/gum#installation"
    exit 1
fi
