#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "jupyterhub"

echo "=== JupyterLab Installer ==="
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed. See docs/INSTALL-PODMAN.md"
    exit 1
fi

if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    echo "Error: User lingering is not enabled."
    echo "Run: sudo loginctl enable-linger $USER"
    exit 1
fi

# Build custom image
echo "Building JupyterLab image..."
echo "  Includes: Python 3.14 + Catppuccin Macchiato theme"
echo
podman build -t jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files and config
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/configs/jupyterhub/jupyterhub_config.py" "$QUADLET_DIR/jupyterlab_config.py"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting JupyterLab..."
systemctl --user start jupyterhub.service

echo
echo "=== JupyterLab installed ==="
echo "  URL:   http://localhost:8000"
echo "  Auth:  None (direct access, LAN-only)"
echo "  Theme: Catppuccin Macchiato"
echo "  Data:  /workspace (shared volume)"
echo
echo "  LAN access: replace 'localhost' with this server's IP"
echo "  See docs/LAN-ACCESS.md for details"
echo
echo "Check status:"
echo "  systemctl --user status jupyterhub.service"
echo "  journalctl --user -f -u jupyterhub.service"
