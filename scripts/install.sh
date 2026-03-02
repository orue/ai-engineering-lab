#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

print_header() {
    echo
    echo -e "${BLUE}╔═══════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║     Homelab Containers — Installer        ║${NC}"
    echo -e "${BLUE}║     Podman Quadlets on Ubuntu 24.04       ║${NC}"
    echo -e "${BLUE}╚═══════════════════════════════════════════╝${NC}"
    echo
    echo -e "${YELLOW}Multi-server note:${NC} Only install stacks assigned to this server."
    echo "  Server 1 (data/compute): PostgreSQL, MongoDB, Ollama"
    echo "  Server 2 (apps):         Web Server, Python, JupyterHub"
    echo "  See docs/MULTI-SERVER.md for details."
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
    esac

    systemctl --user daemon-reload
    echo "  $name uninstalled (volumes preserved)."
    echo
}

# --- Main menu ---
main_menu() {
    while true; do
        echo
        echo "=== Main Menu ==="
        echo
        show_status
        echo "  1) Install PostgreSQL + pgAdmin"
        echo "  2) Install Web Server (Nginx + Node.js)"
        echo "  3) Install MongoDB"
        echo "  4) Install Ollama"
        echo "  5) Install JupyterHub"
        echo "  6) Install Python Backend (FastAPI/Flask/Django)"
        echo "  7) Install ALL stacks"
        echo
        echo "  u) Uninstall a stack"
        echo "  s) Show service status"
        echo "  f) Configure firewall (UFW)"
        echo "  b) Backup volumes"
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
            7)
                "$SCRIPT_DIR/install-postgresql.sh"
                "$SCRIPT_DIR/install-webserver.sh"
                "$SCRIPT_DIR/install-mongodb.sh"
                "$SCRIPT_DIR/install-ollama.sh"
                "$SCRIPT_DIR/install-jupyterhub.sh"
                "$SCRIPT_DIR/install-python.sh"
                ;;
            u|U)
                echo
                echo "Uninstall which stack?"
                echo "  1) PostgreSQL + pgAdmin"
                echo "  2) Web Server"
                echo "  3) MongoDB"
                echo "  4) Ollama"
                echo "  5) JupyterHub"
                echo "  6) Python Backend"
                echo "  b) Back"
                read -rp "Choice: " uchoice
                case "$uchoice" in
                    1) uninstall_stack "PostgreSQL + pgAdmin" postgresql.service pgadmin.service ;;
                    2) uninstall_stack "Web Server" nginx.service node.service ;;
                    3) uninstall_stack "MongoDB" mongodb.service ;;
                    4) uninstall_stack "Ollama" ollama.service ;;
                    5) uninstall_stack "JupyterHub" jupyterhub.service ;;
                    6) uninstall_stack "Python Backend" python.service ;;
                    b|B) ;;
                    *) echo "Invalid choice." ;;
                esac
                ;;
            s|S) show_status ;;
            f|F) "$SCRIPT_DIR/ufw-setup.sh" ;;
            b|B) "$SCRIPT_DIR/backup.sh" ;;
            q|Q) echo "Bye."; exit 0 ;;
            *) echo "Invalid choice." ;;
        esac
    done
}

# --- Entry point ---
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
