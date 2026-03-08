#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "monitoring"

echo "=== Monitoring Stack Installer (Prometheus + Grafana) ==="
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

# Check .env has Grafana password
ENV_FILE="$QUADLET_DIR/.env"
if [ ! -f "$ENV_FILE" ]; then
    echo "Error: No .env file found at $ENV_FILE"
    echo "Run:  cp .env.example $ENV_FILE"
    echo "Then: edit $ENV_FILE and set your passwords"
    exit 1
fi

if ! grep -q '^GF_SECURITY_ADMIN_PASSWORD=' "$ENV_FILE" 2>/dev/null; then
    echo -e "${YELLOW}Warning:${NC} GF_SECURITY_ADMIN_PASSWORD is not set in $ENV_FILE"
    echo "  Grafana will use 'admin' as the default password."
    echo "  To set it now, add this line to $ENV_FILE:"
    echo "    GF_SECURITY_ADMIN_PASSWORD=your_secure_password"
    echo
    read -rp "Continue without setting it? (y/N) " confirm
    if [[ ! "$confirm" =~ ^[Yy] ]]; then
        echo "Aborted. Add the password and re-run."
        exit 1
    fi
fi

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/monitoring/monitoring.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/prometheus-data.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/grafana-data.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/prometheus.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/node-exporter.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/podman-exporter.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/grafana.container" "$QUADLET_DIR/"

# Copy config files
echo "Copying configuration files..."
cp "$PROJECT_DIR/configs/monitoring/prometheus.yml" "$QUADLET_DIR/prometheus.yml"
cp "$PROJECT_DIR/configs/monitoring/grafana-datasource.yml" "$QUADLET_DIR/grafana-datasource.yml"
cp "$PROJECT_DIR/configs/monitoring/grafana-dashboards.yml" "$QUADLET_DIR/grafana-dashboards.yml"

# Download and provision Grafana dashboards
echo "Downloading Grafana dashboards..."
podman volume inspect grafana-data &>/dev/null || podman volume create grafana-data
DASHBOARDS_DIR=$(podman volume inspect grafana-data --format '{{.Mountpoint}}')/dashboards
mkdir -p "$DASHBOARDS_DIR"

# Node Exporter Full (ID 1860)
if curl -sfL "https://grafana.com/api/dashboards/1860/revisions/latest/download" \
    | sed 's/${DS_PROMETHEUS}/Prometheus/g' \
    > "$DASHBOARDS_DIR/node-exporter-full.json" 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} Node Exporter Full dashboard provisioned"
else
    echo -e "  ${YELLOW}!${NC} Could not download dashboard (no internet?) — import manually from Grafana UI (ID 1860)"
    rm -f "$DASHBOARDS_DIR/node-exporter-full.json"
fi

# Podman Exporter (ID 21397)
if curl -sfL "https://grafana.com/api/dashboards/21397/revisions/latest/download" \
    | sed 's/${DS_PROMETHEUS}/Prometheus/g' \
    > "$DASHBOARDS_DIR/podman-exporter.json" 2>/dev/null; then
    echo -e "  ${GREEN}✓${NC} Podman Exporter dashboard provisioned"
else
    echo -e "  ${YELLOW}!${NC} Could not download dashboard (no internet?) — import manually from Grafana UI (ID 21397)"
    rm -f "$DASHBOARDS_DIR/podman-exporter.json"
fi

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting monitoring stack..."
systemctl --user start node-exporter.service
systemctl --user start podman-exporter.service
systemctl --user start prometheus.service
systemctl --user start grafana.service

echo
echo "=== Monitoring stack installed ==="
echo "  Grafana:    http://localhost:3000"
echo "  Prometheus: http://localhost:9090"
echo
echo "  Grafana login:"
echo "    User:     admin"
echo "    Password: GF_SECURITY_ADMIN_PASSWORD from $ENV_FILE"
echo
echo "  IMPORTANT: Grafana sets the admin password on first boot only."
echo "  If you change it in .env later, reset it with:"
echo "    podman exec grafana grafana cli admin reset-admin-password NEW_PASSWORD"
echo
echo "  Pre-installed dashboards (Homelab folder):"
echo "    - Node Exporter Full (host metrics)"
echo "    - Podman Exporter (container metrics)"
echo "  More dashboards at: https://grafana.com/grafana/dashboards/"
echo
echo "Check status:"
echo "  systemctl --user status prometheus.service"
echo "  systemctl --user status grafana.service"
echo "  systemctl --user status node-exporter.service"
echo "  systemctl --user status podman-exporter.service"
