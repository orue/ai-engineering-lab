#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "jupyterhub"

ui_header "JupyterLab Installer"

check_install_prereqs

# Build custom image
echo "Building JupyterLab image..."
echo "  Includes: Python 3.14 + Catppuccin Macchiato theme"
echo
engine build -t localhost/jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"

echo "Staging stack files..."
stage_stack "jupyterhub"
cp "$PROJECT_DIR/configs/jupyterhub/jupyterhub_config.py" "$(stack_config_dir jupyterhub)/jupyterlab_config.py"

echo "Starting JupyterLab..."
start_stack "jupyterhub"

echo
ui_success "JupyterLab installed"
echo "  URL:   http://localhost:8000"
echo "  Auth:  None (direct access, LAN-only)"
echo "  Theme: Catppuccin Macchiato"
echo "  Data:  /workspace (shared volume)"
echo
echo "  LAN access: replace 'localhost' with this server's IP"
echo "  See docs/LAN-ACCESS.md for details"
echo
print_status_hint "jupyterhub"
