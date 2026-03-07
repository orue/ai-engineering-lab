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

# --- Prepare Caddyfile with resolved hosts ---
echo "Setting up Caddy configuration..."
CADDYFILE=$(mktemp) || { echo "Error: failed to create temp file"; exit 1; }
trap 'rm -f "$CADDYFILE" "$CONFIG_JSON"' EXIT
cp "$PROJECT_DIR/configs/dashboard/Caddyfile" "$CADDYFILE"
sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_host}|g" "$CADDYFILE"
sed -i.bak "s|__OLLAMA_HOST__|${ollama_host}|g" "$CADDYFILE"
sed -i.bak "s|__WEBSERVER_HOST__|${webserver_host}|g" "$CADDYFILE"
sed -i.bak "s|__PYTHON_HOST__|${python_host}|g" "$CADDYFILE"
sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_host}|g" "$CADDYFILE"
rm -f "${CADDYFILE}.bak"

# --- Generate config.json from .homelab.conf ---
echo "Generating config.json..."
CONFIG_JSON=$(mktemp) || { echo "Error: failed to create temp file"; exit 1; }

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
        for (( _i=1; _i<=SERVER_COUNT; _i++ )); do
            name_var="SERVER_${_i}_NAME"
            ip_var="SERVER_${_i}_IP"
            stacks_var="SERVER_${_i}_STACKS"
            if [ "$_i" -gt 1 ]; then printf ',\n'; fi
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

# Copy Caddyfile into dashboard-config volume
podman run --rm \
    -v dashboard-config:/data:Z \
    -v "$CADDYFILE:/src/Caddyfile:ro" \
    docker.io/library/alpine:latest \
    cp /src/Caddyfile /data/Caddyfile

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
        cp /src/purify.min.js /data/
        cp /src-config/config.json /data/
        mkdir -p /data/docs
        cp /src-readme/README.md /data/docs/
        cp /src-docs/*.md /data/docs/ 2>/dev/null || true
    '

# Temp files cleaned up by EXIT trap

# Reload systemd
echo "Reloading systemd..."
systemctl --user daemon-reload

# Start services (quadlet units are auto-enabled on boot)
echo "Starting Dashboard..."
systemctl --user start dashboard.service

echo
echo "=== Dashboard installed ==="
echo "  Dashboard: http://localhost:8090"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
echo "Check status:"
echo "  systemctl --user status dashboard.service"
