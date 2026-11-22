#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "python"

ui_header "Python Backend (FastAPI / Flask / Django) Installer"

check_install_prereqs

echo "Staging stack files..."
stage_stack "python"

echo "Starting Python backend..."
start_stack "python"

echo
ui_success "Python Backend installed"
echo "  Python app: http://localhost:8100"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "  Cross-server: To connect to databases on another server, set"
echo "  POSTGRES_HOST, MONGO_HOST, OLLAMA_HOST in your .env file."
echo "  See docs/MULTI-SERVER.md for details."
echo
echo "Mount your project into the volume:"
echo "  $HOMELAB_RUNTIME volume inspect python-app --format '{{.Mountpoint}}'"
echo "  # Copy your FastAPI/Flask/Django project there"
echo
echo "Supported project layouts:"
echo "  FastAPI  — main.py with 'app' (uvicorn)"
echo "  Flask    — app.py (flask run)"
echo "  Django   — manage.py (runserver)"
echo
print_status_hint "python"
