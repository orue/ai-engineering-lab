#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "caddy-proxy"

ui_header "Caddy TLS Reverse Proxy Installer"

check_install_prereqs caddy-proxy

echo "Staging stack files..."
stage_stack "caddy-proxy"

# --- Resolve service hosts ---
load_config 2>/dev/null || true

# Read domain from .env or default to ai-engineering-lab.local
if [ -f "$QUADLET_DIR/.env" ]; then
    proxy_domain=$(grep '^PROXY_DOMAIN=' "$QUADLET_DIR/.env" 2>/dev/null | cut -d'=' -f2 || true)
fi
proxy_domain="${proxy_domain:-ai-engineering-lab.local}"

cloudbeaver_host=$(get_stack_host "postgresql")
dashboard_host=$(get_stack_host "dashboard")
grafana_host=$(get_stack_host "monitoring")
prometheus_host=$(get_stack_host "monitoring")

# Replace localhost with host.containers.internal (reachable from inside the container)
for var in cloudbeaver_host dashboard_host grafana_host prometheus_host; do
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
sed -i.bak "s|__CLOUDBEAVER_HOST__|${cloudbeaver_host}|g" "$CADDYFILE"
sed -i.bak "s|__DASHBOARD_HOST__|${dashboard_host}|g" "$CADDYFILE"
sed -i.bak "s|__GRAFANA_HOST__|${grafana_host}|g" "$CADDYFILE"
sed -i.bak "s|__PROMETHEUS_HOST__|${prometheus_host}|g" "$CADDYFILE"
rm -f "${CADDYFILE}.bak"

# --- Seed volumes ---
echo "Populating caddy-proxy volumes..."

# Ensure volumes exist
ensure_stack_volumes "caddy-proxy"

# Copy Caddyfile into config volume
engine run --rm \
    -v caddy-proxy-config:/data:Z \
    -v "$CADDYFILE:/src/Caddyfile:ro" \
    "$HELPER_IMAGE" \
    cp /src/Caddyfile /data/Caddyfile

# Temp files cleaned up by EXIT trap

echo "Starting Caddy TLS Reverse Proxy..."
start_stack "caddy-proxy"

echo
ui_success "Caddy TLS Reverse Proxy installed"
echo "  HTTPS endpoint: https://<subdomain>.${proxy_domain}:8443"
echo
echo "  Subdomains:"
echo "    cloudbeaver.${proxy_domain}:8443"
echo "    dashboard.${proxy_domain}:8443"
echo "    grafana.${proxy_domain}:8443"
echo "    prometheus.${proxy_domain}:8443"
echo
echo "  Next steps:"
echo "    1. Add DNS entries (see docs/HTTPS-SETUP.md)"
echo "    2. Trust the CA certificate (see docs/HTTPS-SETUP.md)"
echo
print_status_hint "caddy-proxy"
refresh_dashboard_status
