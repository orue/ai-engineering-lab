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

# --- Core function ---

# Usage: destroy_stack <name> <services_csv> <volumes_csv> <quadlet_files_csv> <images_csv>
destroy_stack() {
    local name="$1"
    local IFS=','
    local -a services=($2)
    local -a volumes=($3)
    local -a quadlet_files=($4)
    local -a images=($5)
    unset IFS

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
    echo "Destroying $name..."

    # Stop & disable services
    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
    done

    # Remove quadlet files
    for f in "${quadlet_files[@]}"; do
        rm -f "$QUADLET_DIR/$f"
    done

    # Reload systemd
    systemctl --user daemon-reload

    # Remove volumes
    for vol in "${volumes[@]}"; do
        echo "  Removing volume $vol..."
        podman volume rm "$vol" 2>/dev/null || true
    done

    # Remove images
    for img in "${images[@]}"; do
        echo "  Removing image $img..."
        podman rmi "$img" 2>/dev/null || true
    done

    echo -e "  ${GREEN}$name destroyed.${NC}"
    echo
}

# --- Per-stack destroy functions ---

destroy_postgresql() {
    destroy_stack "PostgreSQL + pgAdmin" \
        "postgresql.service,pgadmin.service" \
        "postgresql-data,pgadmin-data" \
        "postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network" \
        "docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
}

destroy_webserver() {
    destroy_stack "Web Server (Nginx + Node.js)" \
        "nginx.service,node.service" \
        "nginx-config,node-app" \
        "nginx.container,node.container,nginx.volume,node.volume,webserver.network" \
        "docker.io/library/nginx:stable-alpine,docker.io/library/node:24-alpine"
}

destroy_mongodb() {
    destroy_stack "MongoDB" \
        "mongodb.service" \
        "mongodb-data" \
        "mongodb.container,mongodb.volume,mongodb.network" \
        "docker.io/library/mongo:8.0"
}

destroy_ollama() {
    destroy_stack "Ollama" \
        "ollama.service" \
        "ollama-data" \
        "ollama.container,ollama.volume,ollama.network" \
        "docker.io/ollama/ollama:latest"
}

destroy_jupyterhub() {
    destroy_stack "JupyterHub" \
        "jupyterhub.service" \
        "jupyterhub-data" \
        "jupyterhub.container,jupyterhub.volume,jupyterhub.network" \
        "localhost/jupyterhub-homelab:latest"
}

destroy_python() {
    destroy_stack "Python Backend" \
        "python.service" \
        "python-app" \
        "python.container,python.volume,python.network" \
        "docker.io/library/python:3.13-slim"
}

destroy_dashboard() {
    destroy_stack "Dashboard" \
        "dashboard.service" \
        "dashboard-app,dashboard-config" \
        "dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network" \
        "docker.io/library/nginx:stable-alpine"
}

# --- Destroy all (multi-server aware) ---

destroy_all() {
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Destroying stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    # Collect which stacks will be destroyed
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

    # Run each per-stack function without its own confirmation
    for stack in "${to_destroy[@]}"; do
        "destroy_no_confirm_$stack"
    done
}

# --- Per-stack destroy without confirmation (used by destroy_all) ---

destroy_no_confirm_stack() {
    local name="$1"
    local IFS=','
    local -a services=($2)
    local -a volumes=($3)
    local -a quadlet_files=($4)
    local -a images=($5)
    unset IFS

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

destroy_no_confirm_postgresql() {
    destroy_no_confirm_stack "PostgreSQL + pgAdmin" \
        "postgresql.service,pgadmin.service" \
        "postgresql-data,pgadmin-data" \
        "postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network" \
        "docker.io/library/postgres:17,docker.io/dpage/pgadmin4:9.12"
}

destroy_no_confirm_webserver() {
    destroy_no_confirm_stack "Web Server (Nginx + Node.js)" \
        "nginx.service,node.service" \
        "nginx-config,node-app" \
        "nginx.container,node.container,nginx.volume,node.volume,webserver.network" \
        "docker.io/library/nginx:stable-alpine,docker.io/library/node:24-alpine"
}

destroy_no_confirm_mongodb() {
    destroy_no_confirm_stack "MongoDB" \
        "mongodb.service" \
        "mongodb-data" \
        "mongodb.container,mongodb.volume,mongodb.network" \
        "docker.io/library/mongo:8.0"
}

destroy_no_confirm_ollama() {
    destroy_no_confirm_stack "Ollama" \
        "ollama.service" \
        "ollama-data" \
        "ollama.container,ollama.volume,ollama.network" \
        "docker.io/ollama/ollama:latest"
}

destroy_no_confirm_jupyterhub() {
    destroy_no_confirm_stack "JupyterHub" \
        "jupyterhub.service" \
        "jupyterhub-data" \
        "jupyterhub.container,jupyterhub.volume,jupyterhub.network" \
        "localhost/jupyterhub-homelab:latest"
}

destroy_no_confirm_python() {
    destroy_no_confirm_stack "Python Backend" \
        "python.service" \
        "python-app" \
        "python.container,python.volume,python.network" \
        "docker.io/library/python:3.13-slim"
}

destroy_no_confirm_dashboard() {
    destroy_no_confirm_stack "Dashboard" \
        "dashboard.service" \
        "dashboard-app,dashboard-config" \
        "dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network" \
        "docker.io/library/nginx:stable-alpine"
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
    2) destroy_postgresql ;;
    3) destroy_webserver ;;
    4) destroy_mongodb ;;
    5) destroy_ollama ;;
    6) destroy_jupyterhub ;;
    7) destroy_python ;;
    8) destroy_dashboard ;;
    q|Q) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice."; exit 1 ;;
esac

echo -e "${GREEN}=== Destroy complete ===${NC}"
