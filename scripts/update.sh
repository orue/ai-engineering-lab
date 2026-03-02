#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

echo
echo -e "${BLUE}=== Homelab Containers — Update ===${NC}"
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed."
    exit 1
fi

# --- Core helpers ---

# Pull an image and restart service(s) if the image changed.
# Usage: pull_and_restart <image> <service> [service...]
pull_and_restart() {
    local image="$1"
    shift
    local services=("$@")

    echo "  Pulling $image..."
    local old_id
    old_id=$(podman images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    podman pull "$image"

    local new_id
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

# --- Per-stack update functions ---

update_postgresql() {
    echo "Updating PostgreSQL + pgAdmin..."
    pull_and_restart "docker.io/library/postgres:17" "postgresql.service"
    pull_and_restart "docker.io/dpage/pgadmin4:9.12" "pgadmin.service"
    echo
}

update_webserver() {
    echo "Updating Web Server (Nginx + Node.js)..."
    pull_and_restart "docker.io/library/nginx:stable-alpine" "nginx.service"
    pull_and_restart "docker.io/library/node:24-alpine" "node.service"
    echo
}

update_mongodb() {
    echo "Updating MongoDB..."
    pull_and_restart "docker.io/library/mongo:8.0" "mongodb.service"
    echo
}

update_ollama() {
    echo "Updating Ollama..."
    pull_and_restart "docker.io/ollama/ollama:latest" "ollama.service"
    echo
}

update_jupyterhub() {
    echo "Updating JupyterHub (rebuilding local image)..."
    echo "  Building jupyterhub-homelab:latest..."
    podman build -t jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"
    echo "  Restarting jupyterhub.service..."
    systemctl --user restart jupyterhub.service
    echo -e "  ${GREEN}jupyterhub.service restarted${NC}"
    echo
}

update_python() {
    echo "Updating Python Backend..."
    pull_and_restart "docker.io/library/python:3.13-slim" "python.service"
    echo
}

update_dashboard() {
    echo "Updating Dashboard..."

    # Pull newer Nginx image
    pull_and_restart_skip_restart "docker.io/library/nginx:stable-alpine"

    # --- Re-seed volumes (same logic as install-dashboard.sh) ---
    echo "  Re-seeding dashboard volumes..."

    # Resolve service hosts
    load_config 2>/dev/null || true

    local pgadmin_host ollama_host webserver_host python_host jupyterhub_host
    pgadmin_host=$(get_stack_host "postgresql")
    ollama_host=$(get_stack_host "ollama")
    webserver_host=$(get_stack_host "webserver")
    python_host=$(get_stack_host "python")
    jupyterhub_host=$(get_stack_host "jupyterhub")

    # Replace localhost with host.containers.internal
    local var
    for var in pgadmin_host ollama_host webserver_host python_host jupyterhub_host; do
        if [ "${!var}" = "localhost" ] || [ "${!var}" = "127.0.0.1" ]; then
            declare "$var=host.containers.internal"
        fi
    done

    # Prepare Nginx config with resolved hosts
    local NGINX_CONF
    NGINX_CONF=$(mktemp)
    cp "$PROJECT_DIR/configs/dashboard/default.conf" "$NGINX_CONF"
    sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_host}|g" "$NGINX_CONF"
    sed -i.bak "s|__OLLAMA_HOST__|${ollama_host}|g" "$NGINX_CONF"
    sed -i.bak "s|__WEBSERVER_HOST__|${webserver_host}|g" "$NGINX_CONF"
    sed -i.bak "s|__PYTHON_HOST__|${python_host}|g" "$NGINX_CONF"
    sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_host}|g" "$NGINX_CONF"
    rm -f "${NGINX_CONF}.bak"

    # Generate config.json
    local CONFIG_JSON
    CONFIG_JSON=$(mktemp)

    if load_config 2>/dev/null; then
        {
            printf '{\n'
            printf '  "deployment_mode": "%s",\n' "${DEPLOYMENT_MODE:-single}"
            printf '  "this_server": "%s",\n' "${THIS_SERVER:-localhost}"

            printf '  "hosts": {\n'
            printf '    "postgresql": "%s",\n' "$(get_stack_host postgresql)"
            printf '    "webserver": "%s",\n'  "$(get_stack_host webserver)"
            printf '    "mongodb": "%s",\n'    "$(get_stack_host mongodb)"
            printf '    "ollama": "%s",\n'     "$(get_stack_host ollama)"
            printf '    "jupyterhub": "%s",\n' "$(get_stack_host jupyterhub)"
            printf '    "python": "%s",\n'     "$(get_stack_host python)"
            printf '    "pgadmin": "%s"\n'     "$(get_stack_host postgresql)"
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

# Pull image only (no restart) — used by update_dashboard before re-seeding
pull_and_restart_skip_restart() {
    local image="$1"

    echo "  Pulling $image..."
    local old_id
    old_id=$(podman images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    podman pull "$image"

    local new_id
    new_id=$(podman images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    if [ "$old_id" = "$new_id" ] && [ -n "$old_id" ]; then
        echo -e "  ${GREEN}Already up to date${NC} ($image)"
    else
        echo -e "  ${CYAN}New image pulled${NC} ($image)"
    fi
}

# --- Update all (multi-server aware) ---
update_all() {
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")
    local funcs=("update_postgresql" "update_webserver" "update_mongodb" "update_ollama" "update_jupyterhub" "update_python" "update_dashboard")

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Updating stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
        local i
        for (( i=0; i<${#stacks[@]}; i++ )); do
            if is_local_stack "${stacks[$i]}"; then
                "${funcs[$i]}"
            fi
        done
    else
        for func in "${funcs[@]}"; do
            "$func"
        done
    fi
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
    2) update_postgresql ;;
    3) update_webserver ;;
    4) update_mongodb ;;
    5) update_ollama ;;
    6) update_jupyterhub ;;
    7) update_python ;;
    8) update_dashboard ;;
    q|Q) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice."; exit 1 ;;
esac

echo -e "${GREEN}=== Update complete ===${NC}"
