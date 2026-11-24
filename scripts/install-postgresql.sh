#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "postgresql"

ui_header "PostgreSQL + pgAdmin Installer"

check_install_prereqs postgresql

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

echo "Staging stack files..."
stage_stack "postgresql"

echo "Starting PostgreSQL + pgAdmin..."
start_stack "postgresql"

echo
ui_success "PostgreSQL + pgAdmin installed"
echo "  PostgreSQL: localhost:5432"
echo "  pgAdmin:    http://localhost:5050"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "postgresql"
