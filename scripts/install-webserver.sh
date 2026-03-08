#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "webserver"

echo "=== Web Server (Caddy + Node.js) Installer ==="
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
cp "$PROJECT_DIR/quadlets/webserver/webserver.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/caddy.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/node.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/caddy.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/node.container" "$QUADLET_DIR/"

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
echo "=== Web Server installed ==="
echo "  Caddy: http://localhost:8080"
echo "  Node.js runs on the internal webserver network"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status caddy.service"
echo "  systemctl --user status node.service"
