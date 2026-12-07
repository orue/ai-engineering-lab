#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "dashboard"

ui_header "Dashboard Installer"

check_install_prereqs dashboard

# The previous dashboard had a second volume (dashboard-config) for its Caddyfile.
if ! is_docker && [ -f "$QUADLET_DIR/dashboard-config.volume" ]; then
    systemctl --user stop dashboard.service 2>/dev/null || true
    rm -f "$QUADLET_DIR/dashboard-config.volume"
fi

was_installed=false
is_stack_installed dashboard && was_installed=true

echo "Staging stack files..."
stage_stack "dashboard"

echo "Filling the dashboard volume (site, catalog.json, status.json)..."
ensure_stack_volumes "dashboard"
seed_dashboard

echo "Starting Dashboard..."
start_stack "dashboard"
# New definitions reach services that were already running.
[ "$was_installed" = false ] || apply_stack "dashboard"
engine volume rm dashboard-config >/dev/null 2>&1 || true

# The dashboard shows itself too, so write the status after it is up.
write_dashboard_status || ui_warning "Couldn't write status.json; the dashboard shows nothing as installed until a step refreshes it."

echo
ui_success "Dashboard installed"
echo "  Dashboard: http://localhost:8090"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "dashboard"
