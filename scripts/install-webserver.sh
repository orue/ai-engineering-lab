#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "webserver"

echo "=== Web Server (Nginx + Node.js) Installer ==="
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
cp "$PROJECT_DIR/quadlets/webserver/nginx.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/node.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/nginx.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/webserver/node.container" "$QUADLET_DIR/"

# Copy Nginx config into the volume
echo "Setting up Nginx configuration..."
# Create a temporary container to populate the volume
systemctl --user daemon-reload
systemctl --user start nginx-config-volume.service 2>/dev/null || true
podman volume inspect nginx-config &>/dev/null || podman volume create nginx-config
NGINX_VOL_PATH=$(podman volume inspect nginx-config --format '{{.Mountpoint}}')
cp "$PROJECT_DIR/configs/nginx/default.conf" "$NGINX_VOL_PATH/" 2>/dev/null || {
    # If direct copy fails (permission), use a temp container
    podman run --rm -v nginx-config:/data:Z -v "$PROJECT_DIR/configs/nginx:/src:ro" \
        docker.io/library/alpine:latest cp /src/default.conf /data/default.conf
}

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting Node.js backend..."
systemctl --user start node.service

echo "Starting Nginx reverse proxy..."
systemctl --user start nginx.service

# Enable on boot
systemctl --user enable node.service
systemctl --user enable nginx.service

echo
echo "=== Web Server installed ==="
echo "  Nginx: http://localhost:8080"
echo "  Node.js runs on the internal webserver network"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status nginx.service"
echo "  systemctl --user status node.service"
