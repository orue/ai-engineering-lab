#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "caddy-proxy"

echo "=== Caddy TLS Reverse Proxy Installer ==="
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
cp "$PROJECT_DIR/quadlets/caddy-proxy/caddy-proxy.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/caddy-proxy/caddy-proxy-data.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/caddy-proxy/caddy-proxy-config.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/caddy-proxy/caddy-proxy.container" "$QUADLET_DIR/"

# --- Resolve service hosts ---
load_config 2>/dev/null || true

# Read domain from .env or default to homelab.local
if [ -f "$QUADLET_DIR/.env" ]; then
    proxy_domain=$(grep '^PROXY_DOMAIN=' "$QUADLET_DIR/.env" 2>/dev/null | cut -d'=' -f2 || true)
fi
proxy_domain="${proxy_domain:-homelab.local}"

pgadmin_host=$(get_stack_host "postgresql")
ollama_host=$(get_stack_host "ollama")
webserver_host=$(get_stack_host "webserver")
python_host=$(get_stack_host "python")
jupyterhub_host=$(get_stack_host "jupyterhub")
dashboard_host=$(get_stack_host "dashboard")
grafana_host=$(get_stack_host "monitoring")
prometheus_host=$(get_stack_host "monitoring")

# Replace localhost with host.containers.internal (reachable from inside the container)
for var in pgadmin_host ollama_host webserver_host python_host jupyterhub_host dashboard_host grafana_host prometheus_host; do
    if [ "${!var}" = "localhost" ] || [ "${!var}" = "127.0.0.1" ]; then
        declare "$var=host.containers.internal"
    fi
done

# --- Prepare Caddyfile with resolved hosts ---
echo "Setting up Caddy configuration..."
CADDYFILE=$(mktemp) || { echo "Error: failed to create temp file"; exit 1; }
trap 'rm -f "$CADDYFILE"' EXIT
cp "$PROJECT_DIR/configs/caddy-proxy/Caddyfile" "$CADDYFILE"
sed -i.bak "s|__DOMAIN__|${proxy_domain}|g" "$CADDYFILE"
sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_host}|g" "$CADDYFILE"
sed -i.bak "s|__OLLAMA_HOST__|${ollama_host}|g" "$CADDYFILE"
sed -i.bak "s|__WEBSERVER_HOST__|${webserver_host}|g" "$CADDYFILE"
sed -i.bak "s|__PYTHON_HOST__|${python_host}|g" "$CADDYFILE"
sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_host}|g" "$CADDYFILE"
sed -i.bak "s|__DASHBOARD_HOST__|${dashboard_host}|g" "$CADDYFILE"
sed -i.bak "s|__GRAFANA_HOST__|${grafana_host}|g" "$CADDYFILE"
sed -i.bak "s|__PROMETHEUS_HOST__|${prometheus_host}|g" "$CADDYFILE"
rm -f "${CADDYFILE}.bak"

# --- Seed volumes ---
echo "Populating caddy-proxy volumes..."

# Ensure volumes exist
systemctl --user daemon-reload
podman volume inspect caddy-proxy-config &>/dev/null || podman volume create caddy-proxy-config
podman volume inspect caddy-proxy-data &>/dev/null || podman volume create caddy-proxy-data

# Copy Caddyfile into config volume
podman run --rm \
    -v caddy-proxy-config:/data:Z \
    -v "$CADDYFILE:/src/Caddyfile:ro" \
    docker.io/library/alpine:latest \
    cp /src/Caddyfile /data/Caddyfile

# Temp files cleaned up by EXIT trap

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting Caddy TLS Reverse Proxy..."
systemctl --user start caddy-proxy.service

echo
echo "=== Caddy TLS Reverse Proxy installed ==="
echo "  HTTPS endpoint: https://<subdomain>.${proxy_domain}:8443"
echo
echo "  Subdomains:"
echo "    pgadmin.${proxy_domain}:8443"
echo "    jupyter.${proxy_domain}:8443"
echo "    web.${proxy_domain}:8443"
echo "    ollama.${proxy_domain}:8443"
echo "    python.${proxy_domain}:8443"
echo "    dashboard.${proxy_domain}:8443"
echo
echo "  Next steps:"
echo "    1. Add DNS entries (see docs/HTTPS-SETUP.md)"
echo "    2. Trust the CA certificate (see docs/HTTPS-SETUP.md)"
echo
echo "Check status:"
echo "  systemctl --user status caddy-proxy.service"
