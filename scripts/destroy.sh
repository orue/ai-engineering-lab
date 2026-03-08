#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

echo
echo -e "${BLUE}=== Homelab Containers — Destroy ===${NC}"
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed."
    exit 1
fi

# --- Stack data (defined once) ---

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [webserver]="Web Server (Caddy + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
    [caddy-proxy]="Caddy Proxy (TLS)"
    [monitoring]="Monitoring (Prometheus + Grafana)"
)

declare -A STACK_SERVICES=(
    [postgresql]="postgresql.service,pgadmin.service"
    [webserver]="caddy.service,node.service"
    [mongodb]="mongodb.service"
    [ollama]="ollama.service"
    [jupyterhub]="jupyterhub.service"
    [python]="python.service"
    [dashboard]="dashboard.service"
    [caddy-proxy]="caddy-proxy.service"
    [monitoring]="prometheus.service,grafana.service,node-exporter.service,podman-exporter.service"
)

declare -A STACK_VOLUMES=(
    [postgresql]="postgresql-data,pgadmin-data"
    [webserver]="caddy-config,node-app"
    [mongodb]="mongodb-data"
    [ollama]="ollama-data"
    [jupyterhub]="jupyterhub-data"
    [python]="python-app"
    [dashboard]="dashboard-app,dashboard-config"
    [caddy-proxy]="caddy-proxy-data,caddy-proxy-config"
    [monitoring]="prometheus-data,grafana-data"
)

declare -A STACK_QUADLETS=(
    [postgresql]="postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network"
    [webserver]="caddy.container,node.container,caddy.volume,node.volume,webserver.network"
    [mongodb]="mongodb.container,mongodb.volume,mongodb.network"
    [ollama]="ollama.container,ollama.volume,ollama.network"
    [jupyterhub]="jupyterhub.container,jupyterhub.volume,jupyterhub.network"
    [python]="python.container,python.volume,python.network"
    [dashboard]="dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network"
    [caddy-proxy]="caddy-proxy.container,caddy-proxy-data.volume,caddy-proxy-config.volume,caddy-proxy.network"
    [monitoring]="prometheus.container,node-exporter.container,podman-exporter.container,grafana.container,prometheus-data.volume,grafana-data.volume,monitoring.network"
)

declare -A STACK_IMAGES=(
    [postgresql]="docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
    [webserver]="docker.io/library/caddy:2.11.2-alpine,docker.io/library/node:24-alpine3.23"
    [mongodb]="docker.io/library/mongo:8.0"
    [ollama]="docker.io/ollama/ollama:0.17.7"
    [jupyterhub]="localhost/jupyterhub-homelab:latest"
    [python]="docker.io/library/python:3.13.12-slim"
    [dashboard]="docker.io/library/caddy:2.11.2-alpine"
    [caddy-proxy]="docker.io/library/caddy:2.11.2-alpine"
    [monitoring]="docker.io/prom/prometheus:v3.3.0,docker.io/prom/node-exporter:v1.9.0,quay.io/navidys/prometheus-podman-exporter:v1.14.1,docker.io/grafana/grafana:11.6.0"
)

# --- Core function ---

# Usage: destroy_stack [--no-confirm] <stack_key>
destroy_stack() {
    local confirm_first=true
    if [ "${1:-}" = "--no-confirm" ]; then
        confirm_first=false
        shift
    fi

    local key="$1"
    local name="${STACK_NAMES[$key]}"
    local IFS=','
    local -a services=(${STACK_SERVICES[$key]})
    local -a volumes=(${STACK_VOLUMES[$key]})
    local -a quadlet_files=(${STACK_QUADLETS[$key]})
    local -a images=(${STACK_IMAGES[$key]})
    unset IFS

    if [ "$confirm_first" = true ]; then
        echo -e "${RED}This will permanently destroy:${NC}"
        echo "  Stack:    $name"
        echo "  Services: ${services[*]}"
        echo "  Volumes:  ${volumes[*]}"
        echo "  Images:   ${images[*]}"
        echo

        echo -ne "${YELLOW}⚠  WARNING:${NC} This will ${RED}permanently delete all data${NC} for ${BOLD}$name${NC}. "
        read -rp "Type 'yes' to confirm: " confirm
        if [ "$confirm" != "yes" ]; then
            echo "Aborted."
            echo
            return 1
        fi
        echo
    fi

    echo "Destroying $name..."

    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
    done

    for f in "${quadlet_files[@]}"; do
        rm -f "$QUADLET_DIR/$f"
    done

    systemctl --user daemon-reload

    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        podman volume rm "$vol" 2>/dev/null || true
    done

    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        podman rmi "$img" 2>/dev/null || true
    done

    echo -e "  ${GREEN}$name destroyed.${NC}"
    echo
}

# --- Destroy all (multi-server aware) ---

destroy_all() {
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard" "caddy-proxy" "monitoring")

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Destroying stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    local to_destroy=()
    for stack in "${stacks[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            to_destroy+=("$stack")
        fi
    done

    if [ ${#to_destroy[@]} -eq 0 ]; then
        echo "No stacks to destroy on this server."
        return
    fi

    echo -e "${RED}This will permanently destroy ALL stacks:${NC} ${to_destroy[*]}"
    echo
    echo -ne "${YELLOW}⚠  WARNING:${NC} This will ${RED}permanently delete ALL data${NC}. "
    read -rp "Type 'yes' to confirm: " confirm
    if [ "$confirm" != "yes" ]; then
        echo "Aborted."
        return
    fi
    echo

    for stack in "${to_destroy[@]}"; do
        destroy_stack --no-confirm "$stack"
    done
}

# --- Helper: check if a stack has any installed service ---
is_stack_installed() {
    local key="$1"
    local IFS=','
    local -a services=(${STACK_SERVICES[$key]})
    unset IFS
    for svc in "${services[@]}"; do
        if systemctl --user is-active "$svc" &>/dev/null || systemctl --user is-enabled "$svc" &>/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

# --- Main menu ---
STACK_ORDER=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard" "caddy-proxy" "monitoring")

# Build list of installed stacks
installed=()
for stack in "${STACK_ORDER[@]}"; do
    if is_stack_installed "$stack"; then
        installed+=("$stack")
    fi
done

if [ ${#installed[@]} -eq 0 ]; then
    echo -e "${YELLOW}No stacks installed on this server.${NC}"
    exit 0
fi

echo -e "${BOLD}What would you like to destroy?${NC}"
echo
j=1
for stack in "${installed[@]}"; do
    echo -e "  ${CYAN}$j${NC}) ${STACK_NAMES[$stack]}"
    (( j++ ))
done
echo -e "  ${RED}a${NC}) Destroy ${BOLD}ALL${NC} installed stacks"
echo -e "  ${DIM}q) Quit${NC}"
echo
read -rp "Choice: " choice

destroyed=false
case "$choice" in
    a|A) destroy_all && destroyed=true ;;
    q|Q) echo "Bye."; exit 0 ;;
    *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#installed[@]} ]; then
            destroy_stack "${installed[$((choice - 1))]}" && destroyed=true
        else
            echo "Invalid choice."
            exit 1
        fi
        ;;
esac

if [ "$destroyed" = true ]; then
    echo -e "${GREEN}=== Destroy complete ===${NC}"
fi
