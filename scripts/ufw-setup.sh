#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

# SERVICE_UFW_PORTS defined in lib-homelab.sh

echo
echo -e "${BLUE}=== Homelab Containers — Firewall (UFW) ===${NC}"
echo

# Check for UFW
if ! command -v ufw &>/dev/null; then
    echo -e "${RED}Error:${NC} ufw is not installed."
    echo "Install with: sudo apt install ufw"
    exit 1
fi

# Build ordered list of services that have UFW ports
UFW_SERVICES=()
for stack in "${STACK_ORDER[@]}"; do
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if [ -n "${SERVICE_UFW_PORTS[$svc]:-}" ]; then
            UFW_SERVICES+=("$svc")
        fi
    done
done

show_status() {
    echo -e "${DIM}--- Current UFW Status ---${NC}"
    sudo ufw status numbered 2>/dev/null || echo "(UFW is not active)"
    echo
}

open_port() {
    local svc="$1"
    local name port
    name="$(service_display_name "$svc")"
    port="${SERVICE_UFW_PORTS[$svc]}"
    echo -e "  Opening ${BOLD}$name${NC} ($port)..."
    sudo ufw allow "$port" comment "homelab: $name"
    echo -e "  ${GREEN}Done.${NC}"
}

close_port() {
    local svc="$1"
    local name port
    name="$(service_display_name "$svc")"
    port="${SERVICE_UFW_PORTS[$svc]}"
    echo -e "  Closing ${BOLD}$name${NC} ($port)..."
    sudo ufw delete allow "$port" 2>/dev/null || echo "  Rule not found."
    echo -e "  ${GREEN}Done.${NC}"
}

enable_ufw() {
    echo "Enabling UFW..."
    echo "This will also allow SSH (port 22) to prevent lockouts."
    sudo ufw allow 22/tcp comment "SSH"
    sudo ufw --force enable
    echo -e "${GREEN}UFW is active.${NC}"
}

select_service() {
    local prompt="$1"
    echo
    echo -e "  ${BOLD}$prompt${NC}"
    echo
    local j=1
    for svc in "${UFW_SERVICES[@]}"; do
        local name port
        name="$(service_display_name "$svc")"
        port="${SERVICE_UFW_PORTS[$svc]}"
        echo -e "    ${CYAN}$j${NC}) $name ${DIM}($port)${NC}"
        (( j++ ))
    done
    echo -e "    ${DIM}b) Back${NC}"
    echo
    read -rp "  Choose: " schoice

    case "$schoice" in
        b|B) return 1 ;;
        *)
            if [[ "$schoice" =~ ^[0-9]+$ ]] && [ "$schoice" -ge 1 ] && [ "$schoice" -le ${#UFW_SERVICES[@]} ]; then
                SELECTED_SERVICE="${UFW_SERVICES[$((schoice - 1))]}"
                return 0
            else
                echo "  Invalid choice."
                return 1
            fi
            ;;
    esac
}

# Main menu
while true; do
    echo
    echo -e "  ${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo
    echo -e "  ${CYAN}1${NC}) Show UFW status"
    echo -e "  ${CYAN}2${NC}) Open a service port"
    echo -e "  ${CYAN}3${NC}) Close a service port"
    echo -e "  ${CYAN}4${NC}) Open ${BOLD}ALL${NC} service ports"
    echo -e "  ${CYAN}5${NC}) Close ${BOLD}ALL${NC} service ports"
    echo -e "  ${CYAN}6${NC}) Enable UFW ${DIM}(with SSH)${NC}"
    echo -e "  ${DIM}q) Quit${NC}"
    echo
    echo -e "  ${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo
    read -rp "  Choose: " choice

    case "$choice" in
        1)
            echo
            show_status
            ;;
        2)
            if select_service "Open which service port?"; then
                open_port "$SELECTED_SERVICE"
            fi
            ;;
        3)
            if select_service "Close which service port?"; then
                close_port "$SELECTED_SERVICE"
            fi
            ;;
        4)
            echo
            for svc in "${UFW_SERVICES[@]}"; do
                open_port "$svc"
            done
            ;;
        5)
            echo
            for svc in "${UFW_SERVICES[@]}"; do
                close_port "$svc"
            done
            ;;
        6)
            enable_ufw
            ;;
        q|Q)
            echo "Bye."
            exit 0
            ;;
        *)
            echo "  Invalid choice."
            ;;
    esac
done
