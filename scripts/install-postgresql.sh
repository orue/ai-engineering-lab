#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "postgresql"

ui_header "PostgreSQL + pgAdmin Installer"

check_install_prereqs

# Check for environment file
if [ ! -f "$QUADLET_DIR/.env" ]; then
    ui_warning "$QUADLET_DIR/.env not found."
    echo "  Copy .env.example and configure it:"
    echo "    cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    if ! ui_confirm "Continue without .env?"; then
        exit 1
    fi
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
copy_stack_quadlets "postgresql"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
# Start services (quadlet units are auto-enabled on boot)
echo "Starting PostgreSQL..."
systemctl --user start postgresql.service

echo "Starting pgAdmin..."
systemctl --user start pgadmin.service

echo
ui_success "PostgreSQL + pgAdmin installed"
echo "  PostgreSQL: localhost:5432"
echo "  pgAdmin:    http://localhost:5050"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status postgresql.service"
echo "  systemctl --user status pgadmin.service"
