#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "mongodb"

ui_header "MongoDB Installer"

# Check prerequisites
if ! command -v podman &>/dev/null; then
    ui_error "podman is not installed. See docs/INSTALL-PODMAN.md"
    exit 1
fi

if ! loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
    ui_error "User lingering is not enabled."
    echo "    Run: sudo loginctl enable-linger $USER"
    exit 1
fi

# Check for environment file
if [ ! -f "$QUADLET_DIR/.env" ]; then
    ui_warning "$QUADLET_DIR/.env not found."
    echo "  MongoDB requires MONGO_INITDB_ROOT_USERNAME and MONGO_INITDB_ROOT_PASSWORD."
    echo "    cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    if ! ui_confirm "Continue without .env?"; then
        exit 1
    fi
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files and config
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/mongodb/mongodb.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/configs/mongodb/mongod.conf" "$QUADLET_DIR/"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services (quadlet units are auto-enabled on boot)
echo "Starting MongoDB..."
systemctl --user start mongodb.service

echo
ui_success "MongoDB installed"
echo "  MongoDB: localhost:27017"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Connect with:"
echo "  mongosh mongodb://\$MONGO_INITDB_ROOT_USERNAME:\$MONGO_INITDB_ROOT_PASSWORD@localhost:27017"
echo
echo "Check status:"
echo "  systemctl --user status mongodb.service"
