#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

# --- Stack data ---

STACK_ORDER=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [webserver]="Web Server (Nginx + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
)

declare -A STACK_SCRIPTS=(
    [postgresql]="install-postgresql.sh"
    [webserver]="install-webserver.sh"
    [mongodb]="install-mongodb.sh"
    [ollama]="install-ollama.sh"
    [jupyterhub]="install-jupyterhub.sh"
    [python]="install-python.sh"
    [dashboard]="install-dashboard.sh"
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

declare -A STACK_QUADLETS=(
    [postgresql]="postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network"
    [webserver]="nginx.container,node.container,nginx.volume,node.volume,webserver.network"
    [mongodb]="mongodb.container,mongodb.volume,mongodb.network"
    [ollama]="ollama.container,ollama.volume,ollama.network"
    [jupyterhub]="jupyterhub.container,jupyterhub.volume,jupyterhub.network"
    [python]="python.container,python.volume,python.network"
    [dashboard]="dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network"
)

# Display name → service name mapping for status display
declare -a STATUS_LINES=(
    "PostgreSQL=postgresql.service"
    "pgAdmin=pgadmin.service"
    "Nginx=nginx.service"
    "Node.js=node.service"
    "MongoDB=mongodb.service"
    "Ollama=ollama.service"
    "JupyterHub=jupyterhub.service"
    "Python=python.service"
    "Dashboard=dashboard.service"
)

# --- Header ---
print_header() {
    echo
    echo -e "${BLUE}╔═══════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║     Homelab Containers — Installer        ║${NC}"
    echo -e "${BLUE}║     Podman Quadlets on Ubuntu 24.04       ║${NC}"
    echo -e "${BLUE}╚═══════════════════════════════════════════╝${NC}"
    echo

    if load_config 2>/dev/null; then
        if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
            echo -e "  Mode: ${GREEN}single server${NC} (all stacks on this machine)"
        else
            echo -e "  Mode: ${CYAN}multi-server${NC}  |  This machine: ${GREEN}${THIS_SERVER}${NC}"
            local i
            for (( i=1; i<=SERVER_COUNT; i++ )); do
                local name_var="SERVER_${i}_NAME"
                local ip_var="SERVER_${i}_IP"
                local stacks_var="SERVER_${i}_STACKS"
                local marker=""
                if [ "${!name_var}" = "$THIS_SERVER" ]; then
                    marker=" ${GREEN}←${NC}"
                fi
                echo -e "    ${!name_var} (${!ip_var}): ${!stacks_var}${marker}"
            done
        fi
    else
        echo -e "  ${YELLOW}No server configuration found.${NC}"
    fi
    echo
}

# --- Prerequisite checks ---
check_prerequisites() {
    local ok=true

    echo "Checking prerequisites..."
    echo

    # Podman
    if command -v podman &>/dev/null; then
        local ver
        ver=$(podman --version | awk '{print $3}')
        echo -e "  ${GREEN}✓${NC} Podman $ver"
    else
        echo -e "  ${RED}✗${NC} Podman not installed"
        echo "    See docs/INSTALL-PODMAN.md"
        ok=false
    fi

    # Lingering
    if loginctl show-user "$USER" 2>/dev/null | grep -q "Linger=yes"; then
        echo -e "  ${GREEN}✓${NC} User lingering enabled"
    else
        echo -e "  ${RED}✗${NC} User lingering not enabled"
        echo "    Run: sudo loginctl enable-linger $USER"
        ok=false
    fi

    # Podman socket
    if systemctl --user is-active podman.socket &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} Podman socket active"
    else
        echo -e "  ${YELLOW}!${NC} Podman socket not active"
        echo "    Run: systemctl --user enable --now podman.socket"
    fi

    # Quadlet directory
    if [ -d "$QUADLET_DIR" ]; then
        echo -e "  ${GREEN}✓${NC} Quadlet directory exists"
    else
        echo -e "  ${YELLOW}!${NC} Quadlet directory will be created"
        mkdir -p "$QUADLET_DIR"
    fi

    # Environment file
    if [ -f "$QUADLET_DIR/.env" ]; then
        echo -e "  ${GREEN}✓${NC} Environment file found"
    else
        echo -e "  ${YELLOW}!${NC} No .env file — some services need credentials"
        echo "    cp .env.example $QUADLET_DIR/.env"
    fi

    echo
    if [ "$ok" = false ]; then
        echo -e "${RED}Fix the errors above before continuing.${NC}"
        return 1
    fi
    return 0
}

# --- Service status ---
service_status() {
    local service="$1"
    if systemctl --user is-active "$service" &>/dev/null; then
        echo -e "${GREEN}running${NC}"
    elif systemctl --user is-enabled "$service" &>/dev/null 2>&1; then
        echo -e "${YELLOW}stopped${NC}"
    else
        echo -e "${RED}not installed${NC}"
    fi
}

show_status() {
    echo "Service Status:"
    echo
    for entry in "${STATUS_LINES[@]}"; do
        local label="${entry%%=*}"
        local svc="${entry#*=}"
        printf "  %-20s %s\n" "$label" "$(service_status "$svc")"
    done
    echo
}

# --- Uninstall ---
uninstall_stack() {
    local key="$1"
    local name="${STACK_NAMES[$key]}"
    local IFS=','
    local -a services=(${STACK_SERVICES[$key]})
    local -a quadlet_files=(${STACK_QUADLETS[$key]})
    unset IFS

    echo "Uninstalling $name..."
    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
    done

    for f in "${quadlet_files[@]}"; do
        rm -f "$QUADLET_DIR/$f"
    done

    systemctl --user daemon-reload
    echo "  $name uninstalled (volumes preserved)."
    echo
}

# --- Install ALL (multi-server aware) ---
install_all() {
    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Installing stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
    fi

    for stack in "${STACK_ORDER[@]}"; do
        if [ "${DEPLOYMENT_MODE:-single}" != "multi" ] || is_local_stack "$stack"; then
            "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
        fi
    done
}

# --- Main menu ---
main_menu() {
    while true; do
        echo
        echo "=== Main Menu ==="
        echo
        show_status
        local i=1
        for stack in "${STACK_ORDER[@]}"; do
            echo -e "  $i) Install ${STACK_NAMES[$stack]}$(stack_marker "$stack")"
            (( i++ ))
        done
        echo "  8) Install ALL stacks"
        echo
        echo "  u) Uninstall a stack"
        echo "  s) Show service status"
        echo "  c) Configure servers"
        echo "  f) Configure firewall (UFW)"
        echo "  b) Backup volumes"
        echo "  t) Update containers"
        echo "  d) Destroy containers"
        echo "  m) Migrate stack"
        echo "  p) Setup Podman"
        echo "  q) Quit"
        echo
        read -rp "Choice: " choice

        case "$choice" in
            [1-7]) "$SCRIPT_DIR/${STACK_SCRIPTS[${STACK_ORDER[$((choice - 1))]}]}" ;;
            8) install_all ;;
            u|U)
                echo
                echo "Uninstall which stack?"
                local j=1
                for stack in "${STACK_ORDER[@]}"; do
                    echo "  $j) ${STACK_NAMES[$stack]}"
                    (( j++ ))
                done
                echo "  b) Back"
                read -rp "Choice: " uchoice
                case "$uchoice" in
                    [1-7]) uninstall_stack "${STACK_ORDER[$((uchoice - 1))]}" ;;
                    b|B) ;;
                    *) echo "Invalid choice." ;;
                esac
                ;;
            s|S) show_status ;;
            c|C) "$SCRIPT_DIR/setup-servers.sh" ;;
            f|F) "$SCRIPT_DIR/ufw-setup.sh" ;;
            b|B) "$SCRIPT_DIR/backup.sh" ;;
            t|T) "$SCRIPT_DIR/update.sh" ;;
            d|D) "$SCRIPT_DIR/destroy.sh" ;;
            m|M) "$SCRIPT_DIR/migrate.sh" ;;
            p|P) "$SCRIPT_DIR/setup-podman.sh" ;;
            q|Q) echo "Bye."; exit 0 ;;
            *) echo "Invalid choice." ;;
        esac
    done
}

# --- Entry point ---

# Handle --setup flag
if [[ "${1:-}" == "--setup" ]]; then
    "$SCRIPT_DIR/setup-servers.sh"
    exit 0
fi

# First-run: if no config exists, run setup wizard
if [ ! -f "$HOMELAB_CONF" ]; then
    echo -e "${YELLOW}No server configuration found. Running setup wizard...${NC}"
    echo
    "$SCRIPT_DIR/setup-servers.sh"
fi

print_header

if check_prerequisites; then
    main_menu
else
    echo
    read -rp "Continue anyway? (y/N) " answer
    if [[ "$answer" =~ ^[Yy] ]]; then
        main_menu
    fi
fi
