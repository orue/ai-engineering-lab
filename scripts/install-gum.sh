#!/usr/bin/env bash
# install-gum.sh — install gum (arrow-key menus, spinners) from Charm's apt
# repository. All or nothing: if the install fails, the apt source and key
# it added are removed again, so apt is left as it was.
#
# Usage: ./scripts/install-gum.sh [--yes]
#   --yes   Don't ask; do nothing if gum is already installed
#           (ai-engineering-lab.sh uses this to install gum on first start)
set -euo pipefail

assume_yes=false
[ "${1:-}" = "--yes" ] && assume_yes=true

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ui_header "Gum Installer"

# Check if already installed
if command -v gum &>/dev/null; then
    local_ver=$(gum --version 2>/dev/null || echo "unknown")
    echo -e "  ${GREEN}●${NC} gum is already installed (${local_ver})"
    echo
    if [ "$assume_yes" = true ] || ! ui_confirm "Reinstall/upgrade gum?"; then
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
        KEYRING=/etc/apt/keyrings/charm.gpg
        SOURCE=/etc/apt/sources.list.d/charm.list
        # Fetch and check everything before touching apt's config.
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        curl -fsSL https://repo.charm.sh/apt/gpg.key -o "$tmp/charm.key"
        gpg --batch --dearmor -o "$tmp/charm.gpg" "$tmp/charm.key"
        echo "deb [signed-by=$KEYRING] https://repo.charm.sh/apt/ * *" > "$tmp/charm.list"

        added=()
        [ -f "$KEYRING" ] || added+=("$KEYRING")
        [ -f "$SOURCE" ] || added+=("$SOURCE")
        rollback() {
            [ ${#added[@]} -gt 0 ] && sudo rm -f "${added[@]}"
            ui_error "gum installation failed — apt was left as it was"
            exit 1
        }
        trap rollback INT TERM
        sudo install -D -m 0644 "$tmp/charm.gpg" "$KEYRING" || rollback
        sudo install -D -m 0644 "$tmp/charm.list" "$SOURCE" || rollback
        # Refresh only the Charm source; the rest of apt's lists stay as they are.
        sudo apt-get update -qq -o Dir::Etc::sourcelist="$SOURCE" \
            -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 || rollback
        sudo apt-get install -y gum || rollback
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
