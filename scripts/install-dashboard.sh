#!/usr/bin/env bash
# install-dashboard.sh — Install the dashboard stack: build its image, fill its volume and start it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "dashboard"

ui_header "Dashboard Installer"

check_install_prereqs dashboard

was_installed=false
is_stack_installed dashboard && was_installed=true

echo "Staging stack files..."
stage_stack "dashboard"

build_stack_image dashboard || { ui_error "The image build failed; see above."; exit 1; }

echo "Filling the dashboard volume (catalog.json)..."
ensure_stack_volumes "dashboard"
seed_dashboard

echo "Starting Dashboard..."
start_stack "dashboard"
# New definitions reach services that were already running.
[ "$was_installed" = false ] || apply_stack "dashboard"

# The dashboard shows itself too, so write the status after it is up.
write_dashboard_status || ui_warning "Couldn't write status.json; the dashboard shows nothing as installed until a step refreshes it."
sync_status_timer

echo
ui_success "Dashboard installed"
echo "  Dashboard: http://localhost:8090"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "dashboard"
