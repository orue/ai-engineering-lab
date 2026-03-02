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
    [webserver]="Web Server (Nginx + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
)

declare -A STACK_SERVICES=(
    [postgresql]="postgresql.service,pgadmin.service"
    [webserver]="nginx.service,node.service"
    [mongodb]="mongodb.service"
    [ollama]="ollama.service"
    [jupyterhub]="jupyterhub.service"
    [python]="python.service"
    [dashboard]="dashboard.service"
)

declare -A STACK_VOLUMES=(
    [postgresql]="postgresql-data,pgadmin-data"
    [webserver]="nginx-config,node-app"
    [mongodb]="mongodb-data"
    [ollama]="ollama-data"
    [jupyterhub]="jupyterhub-data"
    [python]="python-app"
    [dashboard]="dashboard-app,dashboard-config"
)

declare -A STACK_QUADLETS=(
    [postgresql]="postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network"
    [webserver]="nginx.container,node.container,nginx.volume,node.volume,webserver.network"
    [mongodb]="mongodb.container,mongodb.volume,mongodb.network"
    [ollama]="ollama.container,ollama.volume,ollama.network"
    [jupyterhub]="jupyterhub.container,jupyterhub.volume,jupyterhub.network"
    [python]="python.container,python.volume,python.network"
    [dashboard]="dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network"
)

declare -A STACK_IMAGES=(
    [postgresql]="docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
    [webserver]="docker.io/library/nginx:stable-alpine,docker.io/library/node:24-alpine"
    [mongodb]="docker.io/library/mongo:8.0"
    [ollama]="docker.io/ollama/ollama:latest"
    [jupyterhub]="localhost/jupyterhub-homelab:latest"
    [python]="docker.io/library/python:3.13-slim"
    [dashboard]="docker.io/library/nginx:stable-alpine"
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

        read -rp "⚠ This will permanently delete all data for $name. Type 'yes' to confirm: " confirm
        if [ "$confirm" != "yes" ]; then
            echo "Aborted."
            echo
            return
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
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")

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
    read -rp "⚠ This will permanently delete ALL data. Type 'yes' to confirm: " confirm
    if [ "$confirm" != "yes" ]; then
        echo "Aborted."
        return
    fi
    echo

    for stack in "${to_destroy[@]}"; do
        destroy_stack --no-confirm "$stack"
    done
}

# --- Main menu ---
echo "What would you like to destroy?"
echo
echo "  1) Destroy All"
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
    1) destroy_all ;;
    2) destroy_stack postgresql ;;
    3) destroy_stack webserver ;;
    4) destroy_stack mongodb ;;
    5) destroy_stack ollama ;;
    6) destroy_stack jupyterhub ;;
    7) destroy_stack python ;;
    8) destroy_stack dashboard ;;
    q|Q) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice."; exit 1 ;;
esac

echo -e "${GREEN}=== Destroy complete ===${NC}"
