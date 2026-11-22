#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "mongodb"

ui_header "MongoDB Installer"

check_install_prereqs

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

echo "Staging stack files..."
stage_stack "mongodb"
cp "$PROJECT_DIR/configs/mongodb/mongod.conf" "$(stack_config_dir mongodb)/"

echo "Starting MongoDB..."
start_stack "mongodb"

echo
ui_success "MongoDB installed"
echo "  MongoDB: localhost:27017"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Connect with:"
echo "  mongosh mongodb://\$MONGO_INITDB_ROOT_USERNAME:\$MONGO_INITDB_ROOT_PASSWORD@localhost:27017"
echo
print_status_hint "mongodb"
