#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

ui_header "Homelab Containers — Update"

# Check prerequisites
if ! command -v "$HOMELAB_RUNTIME" &>/dev/null; then
    ui_error "$HOMELAB_RUNTIME is not installed."
    exit 1
fi

# --- Sync repo and quadlet files ---

# Quadlet and config files to copy per stack
declare -A STACK_QUADLET_FILES=(
    [postgresql]="quadlets/postgresql/postgresql.network quadlets/postgresql/postgresql.volume quadlets/postgresql/pgadmin.volume quadlets/postgresql/postgresql.container quadlets/postgresql/pgadmin.container"
    [webserver]="quadlets/webserver/webserver.network quadlets/webserver/caddy.volume quadlets/webserver/node.volume quadlets/webserver/caddy.container quadlets/webserver/node.container"
    [mongodb]="quadlets/mongodb/mongodb.network quadlets/mongodb/mongodb.volume quadlets/mongodb/mongodb.container"
    [ollama]="quadlets/ollama/ollama.network quadlets/ollama/ollama.volume"
    [jupyterhub]="quadlets/jupyterhub/jupyterhub.network quadlets/jupyterhub/jupyterhub.volume quadlets/jupyterhub/jupyterhub.container"
    [python]="quadlets/python/python.network quadlets/python/python.volume quadlets/python/python.container"
    [dashboard]="quadlets/dashboard/dashboard.network quadlets/dashboard/dashboard.volume quadlets/dashboard/dashboard-config.volume quadlets/dashboard/dashboard.container"
    [caddy-proxy]="quadlets/caddy-proxy/caddy-proxy.network quadlets/caddy-proxy/caddy-proxy-data.volume quadlets/caddy-proxy/caddy-proxy-config.volume quadlets/caddy-proxy/caddy-proxy.container"
    [monitoring]="quadlets/monitoring/monitoring.network quadlets/monitoring/prometheus-data.volume quadlets/monitoring/grafana-data.volume quadlets/monitoring/prometheus.container quadlets/monitoring/node-exporter.container quadlets/monitoring/podman-exporter.container quadlets/monitoring/grafana.container"
)

# Extra config files that need special handling (source=destination)
declare -A STACK_CONFIG_FILES=(
    [mongodb]="configs/mongodb/mongod.conf=mongod.conf"
    [jupyterhub]="configs/jupyterhub/jupyterhub_config.py=jupyterlab_config.py"
    [monitoring]="configs/monitoring/prometheus.yml=prometheus.yml,configs/monitoring/grafana-datasource.yml=grafana-datasource.yml"
)

# is_stack_installed is defined in lib-homelab.sh

sync_repo() {
    echo "Pulling latest changes from git..."
    if git -C "$PROJECT_DIR" pull --ff-only; then
        echo -e "  ${GREEN}Repository updated${NC}"
    else
        echo -e "  ${YELLOW}Git pull failed — continuing with local files${NC}"
    fi
    echo

    echo "Syncing quadlet and config files for installed stacks..."
    local synced=0

    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if ! is_stack_installed "$stack"; then
            continue
        fi

        local cfg_dir
        cfg_dir="$(stack_config_dir "$stack")"

        if is_docker; then
            # Compose files (keeps any recorded overrides, e.g. ollama GPU)
            stage_stack "$stack"
        else
            # Copy quadlet files
            for file in ${STACK_QUADLET_FILES[$stack]}; do  # word splitting intentional
                cp "$PROJECT_DIR/$file" "$QUADLET_DIR/"
            done
        fi

        # Handle ollama GPU vs CPU container
        if [ "$stack" = "ollama" ] && ! is_docker; then
            if podman inspect ollama 2>/dev/null | grep -q "nvidia"; then
                cp "$PROJECT_DIR/quadlets/ollama/ollama-gpu.container" "$QUADLET_DIR/ollama.container"
            else
                cp "$PROJECT_DIR/quadlets/ollama/ollama.container" "$QUADLET_DIR/"
            fi
        fi

        # Copy extra config files
        if [ -n "${STACK_CONFIG_FILES[$stack]:-}" ]; then
            local IFS=','
            local -a pairs=(${STACK_CONFIG_FILES[$stack]})
            unset IFS
            for pair in "${pairs[@]}"; do
                local src="${pair%%=*}"
                local dst="${pair#*=}"
                cp "$PROJECT_DIR/$src" "$cfg_dir/$dst"
            done
        fi

        # Docker scrapes cAdvisor instead of podman-exporter
        if [ "$stack" = "monitoring" ] && is_docker; then
            cp "$PROJECT_DIR/configs/monitoring/prometheus.docker.yml" "$cfg_dir/prometheus.yml"
        fi

        echo -e "  ${GREEN}✓${NC} $stack"
        synced=$((synced + 1))
    done

    if [ "$synced" -eq 0 ]; then
        echo -e "  ${YELLOW}No installed stacks found to sync${NC}"
    fi

    # Reload systemd to pick up quadlet changes
    is_docker || systemctl --user daemon-reload
    echo
}

# STACK_NAMES, STACK_SERVICES, etc. are defined in lib-homelab.sh

# Image=service pairs for pull-and-restart (unique to update.sh)
declare -A STACK_PULL=(
    [postgresql]="docker.io/library/postgres:17=postgresql.service,docker.io/dpage/pgadmin4:9.12=pgadmin.service"
    [webserver]="docker.io/library/caddy:2.11.2-alpine=caddy.service,docker.io/library/node:24-alpine3.23=node.service"
    [mongodb]="docker.io/library/mongo:8.0=mongodb.service"
    [ollama]="docker.io/ollama/ollama:0.17.7=ollama.service"
    [python]="docker.io/library/python:3.13.12-slim=python.service"
    [caddy-proxy]="docker.io/library/caddy:2.11.2-alpine=caddy-proxy.service"
    [monitoring]="docker.io/prom/prometheus:v3.3.0=prometheus.service,docker.io/prom/node-exporter:v1.9.0=node-exporter.service,quay.io/navidys/prometheus-podman-exporter:v1.14.1=podman-exporter.service,docker.io/grafana/grafana:11.6.0=grafana.service"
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
    old_id=$(engine images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    engine pull "$image"

    new_id=$(engine images --format '{{.ID}}' "$image" 2>/dev/null | head -1 || true)

    if [ "$old_id" = "$new_id" ] && [ -n "$old_id" ]; then
        echo -e "  ${GREEN}Already up to date${NC} ($image)"
    else
        echo -e "  ${CYAN}New image pulled${NC} ($image)"
    fi

    for svc in "${services[@]}"; do
        echo "  Restarting $svc..."
        service_ctl restart "$svc"
        echo -e "  ${GREEN}$svc restarted${NC}"
    done
}

# Data-driven update for simple stacks (pull image, restart service).
# Usage: update_stack <stack_key>
update_stack() {
    local key="$1"
    echo "Updating ${STACK_NAMES[$key]}..."

    # Docker: compose pulls every image in the project and recreates only the
    # containers whose image changed.
    if is_docker; then
        if [ ! -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
            echo -e "  ${DIM}Not installed — skipping${NC}"
            echo
            return
        fi
        compose_cmd "$key" pull
        compose_cmd "$key" up -d --remove-orphans
        echo
        return
    fi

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
    engine build -t localhost/jupyterhub-homelab:latest "$PROJECT_DIR/configs/jupyterhub/"
    echo "  Updating config..."
    cp "$PROJECT_DIR/configs/jupyterhub/jupyterhub_config.py" "$(stack_config_dir jupyterhub)/jupyterlab_config.py"
    echo "  Recreating container from new image..."
    if is_docker; then
        compose_cmd jupyterhub up -d --force-recreate
    else
        systemctl --user stop jupyterhub.service 2>/dev/null || true
        podman rm -f jupyterhub 2>/dev/null || true
        systemctl --user start jupyterhub.service
    fi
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

    # Replace localhost with host.containers.internal for Caddy proxy config
    local pgadmin_proxy="$pgadmin_host" ollama_proxy="$ollama_host"
    local webserver_proxy="$webserver_host" python_proxy="$python_host" jupyterhub_proxy="$jupyterhub_host"
    local var
    for var in pgadmin_proxy ollama_proxy webserver_proxy python_proxy jupyterhub_proxy; do
        if [ "${!var}" = "localhost" ] || [ "${!var}" = "127.0.0.1" ]; then
            declare "$var=host.containers.internal"
        fi
    done

    # Prepare Caddyfile with resolved hosts
    local CADDYFILE
    CADDYFILE=$(mktemp) || { echo "Error: failed to create temp file"; return 1; }
    cp "$PROJECT_DIR/configs/dashboard/Caddyfile" "$CADDYFILE"
    sed -i.bak "s|__PGADMIN_HOST__|${pgadmin_proxy}|g" "$CADDYFILE"
    sed -i.bak "s|__OLLAMA_HOST__|${ollama_proxy}|g" "$CADDYFILE"
    sed -i.bak "s|__WEBSERVER_HOST__|${webserver_proxy}|g" "$CADDYFILE"
    sed -i.bak "s|__PYTHON_HOST__|${python_proxy}|g" "$CADDYFILE"
    sed -i.bak "s|__JUPYTERHUB_HOST__|${jupyterhub_proxy}|g" "$CADDYFILE"
    rm -f "${CADDYFILE}.bak"

    # Generate config.json
    local CONFIG_JSON
    CONFIG_JSON=$(mktemp) || { echo "Error: failed to create temp file"; rm -f "$CADDYFILE"; return 1; }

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

    # Copy Caddyfile into dashboard-config volume
    engine run --rm \
        -v dashboard-config:/data:Z \
        -v "$CADDYFILE:/src/Caddyfile:ro" \
        docker.io/library/alpine:latest \
        cp /src/Caddyfile /data/Caddyfile

    # Copy app assets + config.json + docs into dashboard-app volume
    engine run --rm \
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

    # Clean up temp files
    rm -f "$CADDYFILE" "$CONFIG_JSON"

    # Restart dashboard
    echo "  Restarting dashboard.service..."
    if is_docker; then
        apply_stack dashboard   # recreate if the pulled image changed
    fi
    service_ctl restart dashboard.service
    echo -e "  ${GREEN}dashboard.service restarted${NC}"
    echo
}

# --- Update all (multi-server aware) ---
update_all() {
    sync_repo

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Updating stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            if [ -n "${STACK_PULL[$stack]:-}" ]; then
                update_stack "$stack"
            else
                "update_$stack"
            fi
        fi
    done
}

# --- Custom update handlers ---
# Stacks with special update logic (function name must be "update_<key>")
# jupyterhub and dashboard have custom handlers defined above.

run_stack_update() {
    local stack="$1"
    # Check for custom update function
    if declare -f "update_$stack" &>/dev/null; then
        "update_$stack"
    elif [ -n "${STACK_PULL[$stack]:-}" ]; then
        update_stack "$stack"
    else
        echo -e "  ${YELLOW}No update handler for $stack${NC}"
    fi
}

# --- Main menu ---
update_options=("Update All" "Sync only")
for stack in "${STACK_ORDER[@]}"; do
    update_options+=("${STACK_NAMES[$stack]}")
done

selected=""
if [ "$HAS_GUM" = true ]; then
    selected=$(printf '%s\n' "${update_options[@]}" | gum filter \
        --header="What would you like to update?" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
else
    echo -e "  ${BOLD}What would you like to update?${NC}"
    echo
    echo -e "    ${CYAN}1${NC}) Update All ${DIM}(git pull + sync + pull images + restart)${NC}"
    echo -e "    ${CYAN}2${NC}) Sync only ${DIM}(git pull + copy quadlet/config files)${NC}"
    j=3
    for stack in "${STACK_ORDER[@]}"; do
        printf "    ${CYAN}%2d${NC}) %s\n" "$j" "${STACK_NAMES[$stack]}"
        j=$((j + 1))
    done
    echo -e "    ${DIM}q) Quit${NC}"
    echo
    read -rp "  Choose: " choice
    case "$choice" in
        1) selected="Update All" ;;
        2) selected="Sync only" ;;
        q|Q) echo "Bye."; exit 0 ;;
        *)
            if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 3 ] && [ "$choice" -le $(( ${#STACK_ORDER[@]} + 2 )) ]; then
                selected="${update_options[$((choice - 1))]}"
            else
                echo "  Invalid choice."; exit 1
            fi ;;
    esac
fi

case "$selected" in
    "Update All") update_all ;;
    "Sync only") sync_repo ;;
    *)
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                run_stack_update "$stack"
                break
            fi
        done
        ;;
esac

ui_success "Update complete"
