#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "monitoring"

ui_header "Monitoring Stack Installer (Prometheus + Grafana)"

check_install_prereqs

# Check .env has Grafana password
ENV_FILE="$QUADLET_DIR/.env"
if [ ! -f "$ENV_FILE" ]; then
    ui_error "No .env file found at $ENV_FILE"
    echo "    Run:  cp .env.example $ENV_FILE"
    echo "    Then: edit $ENV_FILE and set your passwords"
    exit 1
fi

if ! grep -q '^GF_SECURITY_ADMIN_PASSWORD=' "$ENV_FILE" 2>/dev/null; then
    ui_warning "GF_SECURITY_ADMIN_PASSWORD is not set in $ENV_FILE"
    echo "  Grafana will use 'admin' as the default password."
    echo "  To set it now, add this line to $ENV_FILE:"
    echo "    GF_SECURITY_ADMIN_PASSWORD=your_secure_password"
    echo
    if ! ui_confirm "Continue without setting it?"; then
        echo "  Aborted. Add the password and re-run."
        exit 1
    fi
fi

echo "Staging stack files..."
stage_stack "monitoring"

# Copy config files (Docker scrapes cAdvisor instead of podman-exporter)
echo "Copying configuration files..."
CFG_DIR="$(stack_config_dir monitoring)"
if is_docker; then
    cp "$PROJECT_DIR/configs/monitoring/prometheus.docker.yml" "$CFG_DIR/prometheus.yml"
else
    cp "$PROJECT_DIR/configs/monitoring/prometheus.yml" "$CFG_DIR/prometheus.yml"
fi
cp "$PROJECT_DIR/configs/monitoring/grafana-datasource.yml" "$CFG_DIR/grafana-datasource.yml"
cp "$PROJECT_DIR/configs/monitoring/grafana-dashboards.yml" "$CFG_DIR/grafana-dashboards.yml"

# Download Grafana dashboards to a temp dir, then copy them into the
# grafana-data volume through a helper container (the volume's mountpoint
# isn't writable by this user under rootful Docker).
echo "Downloading Grafana dashboards..."
DASHBOARDS_DIR=$(mktemp -d) || { echo "Error: failed to create temp dir"; exit 1; }
trap 'rm -rf "$DASHBOARDS_DIR"' EXIT

# Node Exporter Full (ID 1860)
# shellcheck disable=SC2016  # ${DS_PROMETHEUS} is a literal placeholder
if curl -sfL "https://grafana.com/api/dashboards/1860/revisions/latest/download" \
    | sed 's/${DS_PROMETHEUS}/Prometheus/g' \
    > "$DASHBOARDS_DIR/node-exporter-full.json" 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} Node Exporter Full dashboard provisioned"
else
    echo -e "  ${YELLOW}!${NC} Could not download dashboard (no internet?) — import manually from Grafana UI (ID 1860)"
    rm -f "$DASHBOARDS_DIR/node-exporter-full.json"
fi

# Container metrics: Podman Exporter (ID 21397) or cAdvisor (ID 14282)
if is_docker; then
    ctr_dash_id=14282; ctr_dash_name="cAdvisor"; ctr_dash_file="cadvisor.json"
else
    ctr_dash_id=21397; ctr_dash_name="Podman Exporter"; ctr_dash_file="podman-exporter.json"
fi
# shellcheck disable=SC2016  # ${DS_PROMETHEUS} is a literal placeholder
if curl -sfL "https://grafana.com/api/dashboards/${ctr_dash_id}/revisions/latest/download" \
    | sed 's/${DS_PROMETHEUS}/Prometheus/g' \
    > "$DASHBOARDS_DIR/$ctr_dash_file" 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} ${ctr_dash_name} dashboard provisioned"
else
    echo -e "  ${YELLOW}!${NC} Could not download dashboard (no internet?) — import manually from Grafana UI (ID ${ctr_dash_id})"
    rm -f "$DASHBOARDS_DIR/$ctr_dash_file"
fi

ensure_stack_volumes "monitoring"
# Grafana runs as uid 472 and must own its data volume.
engine run --rm \
    -v grafana-data:/data:Z \
    -v "$DASHBOARDS_DIR:/src:ro" \
    "$HELPER_IMAGE" \
    sh -c 'mkdir -p /data/dashboards && cp /src/*.json /data/dashboards/ 2>/dev/null; chown -R 472:0 /data'

echo "Starting monitoring stack..."
start_stack "monitoring"

echo
ui_success "Monitoring stack installed"
echo "  Grafana:    http://localhost:3000"
echo "  Prometheus: http://localhost:9090"
echo
echo "  Grafana login:"
echo "    User:     admin"
echo "    Password: GF_SECURITY_ADMIN_PASSWORD from $ENV_FILE"
echo
echo "  IMPORTANT: Grafana sets the admin password on first boot only."
echo "  If you change it in .env later, reset it with:"
echo "    $HOMELAB_RUNTIME exec grafana grafana cli admin reset-admin-password NEW_PASSWORD"
echo
echo "  Pre-installed dashboards (Homelab folder):"
echo "    - Node Exporter Full (host metrics)"
echo "    - ${ctr_dash_name} (container metrics)"
echo "  More dashboards at: https://grafana.com/grafana/dashboards/"
echo
print_status_hint "monitoring"
