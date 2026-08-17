#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "webserver"

ui_header "Web Server (Caddy + Node.js) Installer"

check_install_prereqs

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
copy_stack_quadlets "webserver"

# Copy Caddyfile into the volume
echo "Setting up Caddy configuration..."
systemctl --user daemon-reload
podman volume inspect caddy-config &>/dev/null || podman volume create caddy-config

podman run --rm -v caddy-config:/data:Z -v "$PROJECT_DIR/configs/webserver:/src:ro" \
    docker.io/library/alpine:latest cp /src/Caddyfile /data/Caddyfile

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services (quadlet units are auto-enabled on boot)
echo "Starting Node.js backend..."
systemctl --user start node.service

echo "Starting Caddy reverse proxy..."
systemctl --user start caddy.service

echo
ui_success "Web Server installed"
echo "  Caddy: http://localhost:8080"
echo "  Node.js runs on the internal webserver network"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status caddy.service"
echo "  systemctl --user status node.service"
