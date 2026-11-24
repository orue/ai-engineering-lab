#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "dashboard"

ui_header "Dashboard Installer"

check_install_prereqs dashboard

echo "Staging stack files..."
stage_stack "dashboard"

# Caddyfile with this server's pgAdmin host, the web app, config.json and docs
echo "Populating dashboard volumes..."
ensure_stack_volumes "dashboard"
seed_dashboard_volumes

echo "Starting Dashboard..."
start_stack "dashboard"

echo
ui_success "Dashboard installed"
echo "  Dashboard: http://localhost:8090"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "dashboard"
