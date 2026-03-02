#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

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
    printf "  %-20s %s\n" "PostgreSQL" "$(service_status postgresql.service)"
    printf "  %-20s %s\n" "pgAdmin" "$(service_status pgadmin.service)"
    printf "  %-20s %s\n" "Nginx" "$(service_status nginx.service)"
    printf "  %-20s %s\n" "Node.js" "$(service_status node.service)"
    printf "  %-20s %s\n" "MongoDB" "$(service_status mongodb.service)"
    printf "  %-20s %s\n" "Ollama" "$(service_status ollama.service)"
    printf "  %-20s %s\n" "JupyterHub" "$(service_status jupyterhub.service)"
    printf "  %-20s %s\n" "Python" "$(service_status python.service)"
    printf "  %-20s %s\n" "Dashboard" "$(service_status dashboard.service)"
    echo
}

# --- Uninstall ---
uninstall_stack() {
    local name="$1"
    shift
    local services=("$@")

    echo "Uninstalling $name..."
    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
        systemctl --user disable "$svc" 2>/dev/null || true
    done

    # Remove quadlet files for this stack
    case "$name" in
        "PostgreSQL + pgAdmin")
            rm -f "$QUADLET_DIR"/{postgresql.container,pgadmin.container,postgresql.volume,pgadmin.volume,postgresql.network}
            ;;
        "Web Server")
            rm -f "$QUADLET_DIR"/{nginx.container,node.container,nginx.volume,node.volume,webserver.network}
            ;;
        "MongoDB")
            rm -f "$QUADLET_DIR"/{mongodb.container,mongodb.volume,mongodb.network}
            ;;
        "Ollama")
            rm -f "$QUADLET_DIR"/{ollama.container,ollama.volume,ollama.network}
            ;;
        "JupyterHub")
            rm -f "$QUADLET_DIR"/{jupyterhub.container,jupyterhub.volume,jupyterhub.network}
            ;;
        "Python Backend")
            rm -f "$QUADLET_DIR"/{python.container,python.volume,python.network}
            ;;
        "Dashboard")
            rm -f "$QUADLET_DIR"/{dashboard.container,dashboard.volume,dashboard-config.volume,dashboard.network}
            ;;
    esac

    systemctl --user daemon-reload
    echo "  $name uninstalled (volumes preserved)."
    echo
}

# --- Install ALL (multi-server aware) ---
install_all() {
    local stacks=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard")
    local scripts=("install-postgresql.sh" "install-webserver.sh" "install-mongodb.sh" "install-ollama.sh" "install-jupyterhub.sh" "install-python.sh" "install-dashboard.sh")

    load_config 2>/dev/null || true

    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "${CYAN}Installing stacks assigned to this server (${THIS_SERVER})...${NC}"
        echo
        local i
        for (( i=0; i<${#stacks[@]}; i++ )); do
            if is_local_stack "${stacks[$i]}"; then
                "$SCRIPT_DIR/${scripts[$i]}"
            fi
        done
    else
        for script in "${scripts[@]}"; do
            "$SCRIPT_DIR/$script"
        done
    fi
}

# --- Main menu ---
main_menu() {
    while true; do
        echo
        echo "=== Main Menu ==="
        echo
        show_status
        echo -e "  1) Install PostgreSQL + pgAdmin$(stack_marker postgresql)"
        echo -e "  2) Install Web Server (Nginx + Node.js)$(stack_marker webserver)"
        echo -e "  3) Install MongoDB$(stack_marker mongodb)"
        echo -e "  4) Install Ollama$(stack_marker ollama)"
        echo -e "  5) Install JupyterHub$(stack_marker jupyterhub)"
        echo -e "  6) Install Python Backend (FastAPI/Flask/Django)$(stack_marker python)"
        echo -e "  7) Install Dashboard$(stack_marker dashboard)"
        echo "  8) Install ALL stacks"
        echo
        echo "  u) Uninstall a stack"
        echo "  s) Show service status"
        echo "  c) Configure servers"
        echo "  f) Configure firewall (UFW)"
        echo "  b) Backup volumes"
        echo "  t) Update containers"
        echo "  d) Destroy containers"
        echo "  q) Quit"
        echo
        read -rp "Choice: " choice

        case "$choice" in
            1) "$SCRIPT_DIR/install-postgresql.sh" ;;
            2) "$SCRIPT_DIR/install-webserver.sh" ;;
            3) "$SCRIPT_DIR/install-mongodb.sh" ;;
            4) "$SCRIPT_DIR/install-ollama.sh" ;;
            5) "$SCRIPT_DIR/install-jupyterhub.sh" ;;
            6) "$SCRIPT_DIR/install-python.sh" ;;
            7) "$SCRIPT_DIR/install-dashboard.sh" ;;
            8) install_all ;;
            u|U)
                echo
                echo "Uninstall which stack?"
                echo "  1) PostgreSQL + pgAdmin"
                echo "  2) Web Server"
                echo "  3) MongoDB"
                echo "  4) Ollama"
                echo "  5) JupyterHub"
                echo "  6) Python Backend"
                echo "  7) Dashboard"
                echo "  b) Back"
                read -rp "Choice: " uchoice
                case "$uchoice" in
                    1) uninstall_stack "PostgreSQL + pgAdmin" postgresql.service pgadmin.service ;;
                    2) uninstall_stack "Web Server" nginx.service node.service ;;
                    3) uninstall_stack "MongoDB" mongodb.service ;;
                    4) uninstall_stack "Ollama" ollama.service ;;
                    5) uninstall_stack "JupyterHub" jupyterhub.service ;;
                    6) uninstall_stack "Python Backend" python.service ;;
                    7) uninstall_stack "Dashboard" dashboard.service ;;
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
