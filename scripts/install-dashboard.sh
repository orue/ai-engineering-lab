#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh" 2>/dev/null || true
check_server_hint "dashboard"

echo "=== Dashboard Installer ==="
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
cp "$PROJECT_DIR/quadlets/dashboard/dashboard.network" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/dashboard/dashboard.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/dashboard/dashboard-config.volume" "$QUADLET_DIR/"
cp "$PROJECT_DIR/quadlets/dashboard/dashboard.container" "$QUADLET_DIR/"

# --- Resolve service hosts ---
load_config 2>/dev/null || true

pgadmin_host=$(get_stack_host "postgresql")
ollama_host=$(get_stack_host "ollama")
webserver_host=$(get_stack_host "webserver")
python_host=$(get_stack_host "python")
jupyterhub_host=$(get_stack_host "jupyterhub")

# Replace localhost with host.containers.internal (reachable from inside the container)
for var in pgadmin_host ollama_host webserver_host python_host jupyterhub_host; do
    if [ "${!var}" = "localhost" ] || [ "${!var}" = "127.0.0.1" ]; then
        declare "$var=host.containers.internal"
    fi
done

# --- Prepare Nginx config with resolved hosts ---
echo "Setting up Nginx configuration..."
NGINX_CONF=$(mktemp)
cp "$PROJECT_DIR/configs/dashboard/default.conf" "$NGINX_CONF"
sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_host}|g" "$NGINX_CONF"
sed -i.bak "s|__OLLAMA_HOST__|${ollama_host}|g" "$NGINX_CONF"
sed -i.bak "s|__WEBSERVER_HOST__|${webserver_host}|g" "$NGINX_CONF"
sed -i.bak "s|__PYTHON_HOST__|${python_host}|g" "$NGINX_CONF"
sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_host}|g" "$NGINX_CONF"
rm -f "${NGINX_CONF}.bak"

# --- Generate config.json from .homelab.conf ---
echo "Generating config.json..."
CONFIG_JSON=$(mktemp)

if load_config 2>/dev/null; then
    {
        printf '{\n'
        printf '  "deployment_mode": "%s",\n' "${DEPLOYMENT_MODE:-single}"
        printf '  "this_server": "%s",\n' "${THIS_SERVER:-localhost}"

        # Build hosts map
        printf '  "hosts": {\n'
        printf '    "postgresql": "%s",\n' "$(get_stack_host postgresql)"
        printf '    "webserver": "%s",\n'  "$(get_stack_host webserver)"
        printf '    "mongodb": "%s",\n'    "$(get_stack_host mongodb)"
        printf '    "ollama": "%s",\n'     "$(get_stack_host ollama)"
        printf '    "jupyterhub": "%s",\n' "$(get_stack_host jupyterhub)"
        printf '    "python": "%s",\n'     "$(get_stack_host python)"
        printf '    "pgadmin": "%s"\n'     "$(get_stack_host postgresql)"
        printf '  },\n'

        # Build servers array
        printf '  "servers": [\n'
        local_i=0
        for (( local_i=1; local_i<=SERVER_COUNT; local_i++ )); do
            local name_var="SERVER_${local_i}_NAME"
            local ip_var="SERVER_${local_i}_IP"
            local stacks_var="SERVER_${local_i}_STACKS"
            if [ "$local_i" -gt 1 ]; then printf ',\n'; fi
            printf '    {"name": "%s", "ip": "%s", "stacks": "%s"}' \
                "${!name_var}" "${!ip_var}" "${!stacks_var}"
        done
        printf '\n  ]\n'
        printf '}\n'
    } > "$CONFIG_JSON"
else
    cat > "$CONFIG_JSON" << 'ENDJSON'
{
  "deployment_mode": "single",
  "this_server": "localhost",
  "hosts": {},
  "servers": []
}
ENDJSON
fi

# --- Seed volumes using temp containers ---
echo "Populating dashboard volumes..."

# Ensure volumes exist
systemctl --user daemon-reload
podman volume inspect dashboard-config &>/dev/null || podman volume create dashboard-config
podman volume inspect dashboard-app &>/dev/null || podman volume create dashboard-app

# Copy Nginx config into dashboard-config volume
podman run --rm \
    -v dashboard-config:/data:Z \
    -v "$NGINX_CONF:/src/default.conf:ro" \
    docker.io/library/alpine:latest \
    cp /src/default.conf /data/default.conf

# Copy app assets + config.json + docs into dashboard-app volume
podman run --rm \
    -v dashboard-app:/data:Z \
    -v "$PROJECT_DIR/configs/dashboard:/src:ro" \
    -v "$CONFIG_JSON:/src-config/config.json:ro" \
    -v "$PROJECT_DIR/docs:/src-docs:ro" \
    -v "$PROJECT_DIR/README.md:/src-readme/README.md:ro" \
    docker.io/library/alpine:latest \
    sh -c '
        cp /src/index.html /data/
        cp /src/style.css /data/
        cp /src/app.js /data/
        cp /src/marked.min.js /data/
        cp /src-config/config.json /data/
        mkdir -p /data/docs
        cp /src-readme/README.md /data/docs/
        cp /src-docs/*.md /data/docs/ 2>/dev/null || true
    '

# Clean up temp files
rm -f "$NGINX_CONF" "$CONFIG_JSON"

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services
echo "Starting Dashboard..."
systemctl --user start dashboard.service

# Enable on boot
systemctl --user enable dashboard.service

echo
echo "=== Dashboard installed ==="
echo "  Dashboard: http://localhost:8090"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status dashboard.service"
