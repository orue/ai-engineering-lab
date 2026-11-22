#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "webserver"

ui_header "Web Server (Caddy + Node.js) Installer"

check_install_prereqs

echo "Staging stack files..."
stage_stack "webserver"

# Copy Caddyfile into the volume
echo "Setting up Caddy configuration..."
ensure_stack_volumes "webserver"

engine run --rm -v caddy-config:/data:Z -v "$PROJECT_DIR/configs/webserver:/src:ro" \
    "$HELPER_IMAGE" cp /src/Caddyfile /data/Caddyfile

echo "Starting Node.js backend + Caddy reverse proxy..."
start_stack "webserver"

echo
ui_success "Web Server installed"
echo "  Caddy: http://localhost:8080"
echo "  Node.js runs on the internal webserver network"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "webserver"
