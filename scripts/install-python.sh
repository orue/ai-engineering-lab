#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "python"

echo "=== Python Backend (FastAPI / Flask / Django) Installer ==="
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

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/python/python.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/python/python.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/python/python.container" "$QUADLET_DIR/"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
# Start services (quadlet units are auto-enabled on boot)
echo "Starting Python backend..."
systemctl --user start python.service

echo
echo "=== Python Backend installed ==="
echo "  Python app: http://localhost:8100"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "  Cross-server: To connect to databases on another server, set"
echo "  POSTGRES_HOST, MONGO_HOST, OLLAMA_HOST in your .env file."
echo "  See docs/MULTI-SERVER.md for details."
echo
echo "Mount your project into the volume:"
echo "  podman volume inspect python-app --format '{{.Mountpoint}}'"
echo "  # Copy your FastAPI/Flask/Django project there"
echo
echo "Supported project layouts:"
echo "  FastAPI  — main.py with 'app' (uvicorn)"
echo "  Flask    — app.py (flask run)"
echo "  Django   — manage.py (runserver)"
echo
echo "Check status:"
echo "  systemctl --user status python.service"
