#!/usr/bin/env bash
# install-monitoring.sh — Install the monitoring stack (Prometheus, Grafana, Loki).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "monitoring"

ui_header "Monitoring (Prometheus + Grafana + Loki) Installer"

check_install_prereqs monitoring

# The admin password is made once and kept in .env.
ensure_env_secret GF_SECURITY_ADMIN_PASSWORD 20

was_installed=false
is_stack_installed monitoring && was_installed=true

echo "Staging stack files..."
stage_stack "monitoring"
# Also writes prometheus-agents.json: one entry per server, from the server list.
copy_stack_config_files "monitoring"

ensure_stack_volumes "monitoring"
echo "Starting Prometheus, Loki and Grafana..."
start_stack "monitoring"
[ "$was_installed" = false ] || apply_stack "monitoring"

echo "Waiting for Grafana..."
wait_for_container ailab-grafana 150 \
    || ui_warning "Grafana isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-grafana' || echo 'journalctl --user -u ailab-grafana.service')"

echo
ui_success "Monitoring installed"
echo "  Grafana:    http://localhost:3000  (user admin, password GF_SECURITY_ADMIN_PASSWORD in .env)"
echo "  Prometheus: http://localhost:9090"
echo "  Dashboards: Hosts, Containers, GPU, Lab stacks (folder AI-LAB)"
echo
echo "  Metrics and logs come from the monitoring agent: install it on every server"
echo "  (menu: Install a stack → Monitoring agent). Servers added later: re-run this installer."
echo "  The agent on a server with a GPU is picked up on the next run of this installer;"
echo "  for a GPU on another server list its name in MONITORING_GPU_SERVERS in .env."
echo
print_status_hint "monitoring"
refresh_dashboard_status
