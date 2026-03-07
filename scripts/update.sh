#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/lib-homelab.sh"

echo
echo -e "${BLUE}=== Homelab Containers — Update ===${NC}"
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed."
    exit 1
fi

# --- Stack data (image=service pairs, comma-separated) ---

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [webserver]="Web Server (Nginx + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
)

declare -A STACK_PULL=(
    [postgresql]="docker.io/library/postgres:17=postgresql.service,docker.io/dpage/pgadmin4:9.12=pgadmin.service"
    [webserver]="docker.io/library/nginx:1.28.2-alpine=nginx.service,docker.io/library/node:24-alpine3.23=node.service"
    [mongodb]="docker.io/library/mongo:8.0=mongodb.service"
    [ollama]="docker.io/ollama/ollama:0.17.7=ollama.service"
    [python]="docker.io/library/python:3.13.12-slim=python.service"
)

# --- Core helpers ---

# Pull an image and optionally restart service(s).
# Usage: pull_and_restart <image> [service...]
pull_and_restart() {
    local image="$1"
    shift
    local services=("$@")

    echo "  Pulling $image..."
    local old_id new_id
    old_id=$(podman images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    podman pull "$image"

    new_id=$(podman images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    if [ "$old_id" = "$new_id" ] && [ -n "$old_id" ]; then
        echo -e "  ${GREEN}Already up to date${NC} ($image)"
    else
        echo -e "  ${CYAN}New image pulled${NC} ($image)"
    fi

    for svc in "${services[@]}"; do
        echo "  Restarting $svc..."
        systemctl --user restart "$svc"
        echo -e "  ${GREEN}$svc restarted${NC}"
    done
}

# Data-driven update for simple stacks (pull image, restart service).
# Usage: update_stack <stack_key>
update_stack() {
    local key="$1"
    echo "Updating ${STACK_NAMES[$key]}..."

    local IFS=','
    local -a pairs=(${STACK_PULL[$key]})
    unset IFS

    for pair in "${pairs[@]}"; do
        local image="${pair%%=*}"
        local service="${pair#*=}"
        pull_and_restart "$image" "$service"
    done
    echo
}

# --- Custom update functions (non-trivial logic) ---

update_jupyterhub() {
    echo "Updating JupyterHub (rebuilding local image)..."
    echo "  Building jupyterhub-homelab:latest..."
    podman build -t jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"
    echo "  Updating config..."
    cp "$PROJECT_DIR/configs/jupyterhub/jupyterhub_config.py" "$QUADLET_DIR/"
    echo "  Restarting jupyterhub.service..."
    systemctl --user restart jupyterhub.service
    echo -e "  ${GREEN}jupyterhub.service restarted${NC}"
    echo
}

update_dashboard() {
    echo "Updating Dashboard..."

    # Pull newer Caddy image (no restart yet — re-seed volumes first)
    pull_and_restart "docker.io/library/caddy:2.11.2-alpine"

    # --- Re-seed volumes (same logic as install-dashboard.sh) ---
    echo "  Re-seeding dashboard volumes..."

    # Resolve service hosts
    local has_config=false
    load_config 2>/dev/null && has_config=true

    local pgadmin_host ollama_host webserver_host python_host jupyterhub_host mongodb_host
    pgadmin_host=$(get_stack_host "postgresql")
    ollama_host=$(get_stack_host "ollama")
    webserver_host=$(get_stack_host "webserver")
    python_host=$(get_stack_host "python")
    jupyterhub_host=$(get_stack_host "jupyterhub")
    mongodb_host=$(get_stack_host "mongodb")

    # Replace localhost with host.containers.internal for Nginx proxy config
    local pgadmin_proxy="$pgadmin_host" ollama_proxy="$ollama_host"
    local webserver_proxy="$webserver_host" python_proxy="$python_host" jupyterhub_proxy="$jupyterhub_host"
    local var
    for var in pgadmin_proxy ollama_proxy webserver_proxy python_proxy jupyterhub_proxy; do
        if [ "${!var}" = "localhost" ] || [ "${!var}" = "127.0.0.1" ]; then
            declare "$var=host.containers.internal"
        fi
    done

    # Prepare Nginx config with resolved hosts
    local NGINX_CONF
    NGINX_CONF=$(mktemp) || { echo "Error: failed to create temp file"; return 1; }
    cp "$PROJECT_DIR/configs/dashboard/default.conf" "$NGINX_CONF"
    sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_proxy}|g" "$NGINX_CONF"
    sed -i.bak "s|__OLLAMA_HOST__|${ollama_proxy}|g" "$NGINX_CONF"
    sed -i.bak "s|__WEBSERVER_HOST__|${webserver_proxy}|g" "$NGINX_CONF"
    sed -i.bak "s|__PYTHON_HOST__|${python_proxy}|g" "$NGINX_CONF"
    sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_proxy}|g" "$NGINX_CONF"
    rm -f "${NGINX_CONF}.bak"

    # Generate config.json
    local CONFIG_JSON
    CONFIG_JSON=$(mktemp) || { echo "Error: failed to create temp file"; rm -f "$NGINX_CONF"; return 1; }

    if [ "$has_config" = true ]; then
        {
            printf '{\n'
            printf '  "deployment_mode": "%s",\n' "${DEPLOYMENT_MODE:-single}"
            printf '  "this_server": "%s",\n' "${THIS_SERVER:-localhost}"

            printf '  "hosts": {\n'
            printf '    "postgresql": "%s",\n' "$pgadmin_host"
            printf '    "webserver": "%s",\n'  "$webserver_host"
            printf '    "mongodb": "%s",\n'    "$mongodb_host"
            printf '    "ollama": "%s",\n'     "$ollama_host"
            printf '    "jupyterhub": "%s",\n' "$jupyterhub_host"
            printf '    "python": "%s",\n'     "$python_host"
            printf '    "pgadmin": "%s"\n'     "$pgadmin_host"
            printf '  },\n'

            printf '  "servers": [\n'
            local local_i=0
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

    # Restart dashboard
    echo "  Restarting dashboard.service..."
    systemctl --user restart dashboard.service
    echo -e "  ${GREEN}dashboard.service restarted${NC}"
    echo
}

# --- Update all (multi-server aware) ---
update_all() {
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Updating stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    local stack
    for stack in "${stacks[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            if [ -n "${STACK_PULL[$stack]:-}" ]; then
                update_stack "$stack"
            else
                "update_$stack"
            fi
        fi
    done
}

# --- Main menu ---
echo "What would you like to update?"
echo
echo "  1) Update All"
echo "  2) PostgreSQL + pgAdmin"
echo "  3) Web Server (Nginx + Node.js)"
echo "  4) MongoDB"
echo "  5) Ollama"
echo "  6) JupyterHub"
echo "  7) Python Backend"
echo "  8) Dashboard"
echo "  q) Quit"
echo
read -rp "Choice: " choice

case "$choice" in
    1) update_all ;;
    2) update_stack postgresql ;;
    3) update_stack webserver ;;
    4) update_stack mongodb ;;
    5) update_stack ollama ;;
    6) update_jupyterhub ;;
    7) update_stack python ;;
    8) update_dashboard ;;
    q|Q) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice."; exit 1 ;;
esac

echo -e "${GREEN}=== Update complete ===${NC}"
