#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "caddy-proxy"

ui_header "Caddy TLS Reverse Proxy Installer"

check_install_prereqs caddy-proxy

was_installed=false
is_stack_installed caddy-proxy && was_installed=true

echo "Staging stack files..."
stage_stack "caddy-proxy"

# --- Resolve service hosts ---
load_config 2>/dev/null || true

# Read domain from .env or default to ai-engineering-lab.local
if [ -f "$QUADLET_DIR/.env" ]; then
    proxy_domain=$(grep '^PROXY_DOMAIN=' "$QUADLET_DIR/.env" 2>/dev/null | cut -d'=' -f2 || true)
fi
proxy_domain="${proxy_domain:-ai-engineering-lab.local}"

# Where Caddy reaches each service (name and container port when it runs here).
cloudbeaver_upstream=$(lab_endpoint postgresql cloudbeaver 8978 8978)
dashboard_upstream=$(lab_endpoint dashboard dashboard 80 8090)
grafana_upstream=$(lab_endpoint monitoring grafana 3000 3000)
prometheus_upstream=$(lab_endpoint monitoring prometheus 9090 9090)

# --- Prepare Caddyfile with resolved hosts ---
echo "Setting up Caddy configuration..."
CADDYFILE=$(mktemp) || { echo "Error: failed to create temp file"; exit 1; }
trap 'rm -f "$CADDYFILE"' EXIT
cp "$PROJECT_DIR/configs/caddy-proxy/Caddyfile" "$CADDYFILE"
sed -i.bak "s|__DOMAIN__|${proxy_domain}|g" "$CADDYFILE"
sed -i.bak "s|__CLOUDBEAVER_UPSTREAM__|${cloudbeaver_upstream}|g" "$CADDYFILE"
sed -i.bak "s|__DASHBOARD_UPSTREAM__|${dashboard_upstream}|g" "$CADDYFILE"
sed -i.bak "s|__GRAFANA_UPSTREAM__|${grafana_upstream}|g" "$CADDYFILE"
sed -i.bak "s|__PROMETHEUS_UPSTREAM__|${prometheus_upstream}|g" "$CADDYFILE"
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
# New definitions reach services that were already running.
[ "$was_installed" = false ] || apply_stack "caddy-proxy"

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
