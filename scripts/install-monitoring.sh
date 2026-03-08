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

# Create quadlet directory
mkdir -p "$QUADLET_DIR"

# Copy quadlet files
echo "Copying quadlet files..."
cp "$PROJECT_DIR/quadlets/monitoring/monitoring.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/prometheus-data.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/grafana-data.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/prometheus.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/node-exporter.container" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/monitoring/grafana.container" "$QUADLET_DIR/"

# Copy config files
echo "Copying configuration files..."
cp "$PROJECT_DIR/configs/monitoring/prometheus.yml" "$QUADLET_DIR/prometheus.yml"
cp "$PROJECT_DIR/configs/monitoring/grafana-datasource.yml" "$QUADLET_DIR/grafana-datasource.yml"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting monitoring stack..."
systemctl --user start node-exporter.service
systemctl --user start prometheus.service
systemctl --user start grafana.service

echo
echo "=== Monitoring stack installed ==="
echo "  Grafana:    http://localhost:3000"
echo "  Prometheus: http://localhost:9090"
echo
echo "  Grafana login:"
echo "    User:     admin"
echo "    Password: (GF_SECURITY_ADMIN_PASSWORD from .env)"
echo
echo "  Recommended Grafana dashboards (import by ID):"
echo "    1860  — Node Exporter Full"
echo "   13946  — Node Exporter Quickstart"
echo
echo "Check status:"
echo "  systemctl --user status prometheus.service"
echo "  systemctl --user status grafana.service"
echo "  systemctl --user status node-exporter.service"
