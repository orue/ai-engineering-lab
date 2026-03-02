#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "mongodb"

echo "=== MongoDB Installer ==="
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
    echo "MongoDB requires MONGO_INITDB_ROOT_USERNAME and MONGO_INITDB_ROOT_PASSWORD."
    echo "Copy .env.example and configure it:"
    echo "  cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    read -rp "Continue without .env? (y/N) " answer
    if [[ ! "$answer" =~ ^[Yy] ]]; then
        exit 1
    fi
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.container" "$QUADLET_DIR/"

# Copy MongoDB config into the volume
echo "Setting up MongoDB configuration..."
podman volume inspect mongodb-data &>/dev/null || podman volume create mongodb-data
# Ensure the log directory exists inside the container on first run
# The mongod.conf will be bind-mounted separately

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting MongoDB..."
systemctl --user start mongodb.service

# Enable on boot
systemctl --user enable mongodb.service

echo
echo "=== MongoDB installed ==="
echo "  MongoDB: localhost:27017"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Connect with:"
echo "  mongosh mongodb://\$MONGO_INITDB_ROOT_USERNAME:\$MONGO_INITDB_ROOT_PASSWORD@localhost:27017"
echo
echo "Check status:"
echo "  systemctl --user status mongodb.service"
