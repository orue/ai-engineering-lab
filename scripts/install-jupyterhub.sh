#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "jupyterhub"

echo "=== JupyterHub Installer ==="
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

# Check for environment file
if [ ! -f "$QUADLET_DIR/.env" ]; then
    echo "Warning: $QUADLET_DIR/.env not found."
    echo "JupyterHub requires JUPYTERHUB_ADMIN_USER and JUPYTERHUB_ADMIN_PASSWORD."
    echo "Copy .env.example and configure it:"
    echo "  cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    read -rp "Continue without .env? (y/N) " answer
    if [[ ! "$answer" =~ ^[Yy] ]]; then
        exit 1
    fi
fi

# Build custom image
echo "Building JupyterHub image (this may take several minutes)..."
echo "  Includes: Python 3.14 + Catppuccin theme"
echo
podman build -t jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files and config
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/jupyterhub/jupyterhub.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/configs/jupyterhub/jupyterhub_config.py" "$QUADLET_DIR/"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services (quadlet units are auto-enabled on boot)
echo "Starting JupyterHub..."
systemctl --user start jupyterhub.service

echo
echo "=== JupyterHub installed ==="
echo "  URL: http://localhost:8000"
echo "  Kernel: Python 3.14"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "  Cross-server: To connect to databases on another server, set"
echo "  POSTGRES_HOST, MONGO_HOST, OLLAMA_HOST in your .env file."
echo "  See docs/MULTI-SERVER.md for details."
echo
echo "Check status:"
echo "  systemctl --user status jupyterhub.service"
