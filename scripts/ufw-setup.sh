#!/usr/bin/env bash
# ufw-setup.sh — Open the firewall ports of the installed services in UFW.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

# SERVICE_UFW_PORTS defined in lib-ai-engineering-lab.sh

ui_header "AI-LAB — Firewall (UFW)"

# Check for UFW
if ! command -v ufw &>/dev/null; then
    ui_error "ufw is not installed."
    echo "  Install with: sudo apt install ufw"
    exit 1
fi

echo "  UFW is one of the layers: a cloud provider's firewall is separate, and Docker's"
echo "  published ports bypass UFW. To limit where ports answer: ./scripts/network-access.sh"

# Build ordered list of services that have UFW ports
UFW_SERVICES=()
UFW_LABELS=()
for stack in "${STACK_ORDER[@]}"; do
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if [ -n "${SERVICE_UFW_PORTS[$svc]:-}" ]; then
            UFW_SERVICES+=("$svc")
            UFW_LABELS+=("$(service_display_name "$svc") (${SERVICE_UFW_PORTS[$svc]})")
        fi
    done
done

show_status() {
    echo
    echo -e "  ${DIM}--- Current UFW Status ---${NC}"
    sudo ufw status numbered 2>/dev/null || echo "  (UFW is not active)"
    echo
}

open_port() {
    local svc="$1"
    local name port
    name="$(service_display_name "$svc")"
    port="${SERVICE_UFW_PORTS[$svc]}"
    echo -e "  Opening ${BOLD}$name${NC} ($port)..."
    sudo ufw allow "$port" comment "ai-engineering-lab: $name"
    ui_success "$name opened"
}

close_port() {
    local svc="$1"
    local name port
    name="$(service_display_name "$svc")"
    port="${SERVICE_UFW_PORTS[$svc]}"
    echo -e "  Closing ${BOLD}$name${NC} ($port)..."
    sudo ufw delete allow "$port" 2>/dev/null || echo "  Rule not found."
    ui_success "$name closed"
}

enable_ufw() {
    echo "  Enabling UFW..."
    echo "  This will also allow SSH (port 22) to prevent lockouts."
    sudo ufw allow 22/tcp comment "SSH"
    sudo ufw --force enable
    ui_success "UFW is active"
}

select_service() {
    local header="$1"
    local selected
    selected=$(ui_choose "$header" "${UFW_LABELS[@]}") || return 1

    # Find matching service by label
    local i
    for (( i=0; i<${#UFW_LABELS[@]}; i++ )); do
        if [ "${UFW_LABELS[$i]}" = "$selected" ]; then
            SELECTED_SERVICE="${UFW_SERVICES[$i]}"
            return 0
        fi
    done
    return 1
}

# Main menu
MENU_OPTIONS=(
    "Show UFW status"
    "Open a service port"
    "Close a service port"
    "Open ALL service ports"
    "Close ALL service ports"
    "Enable UFW (with SSH)"
    "Quit"
)

while true; do
    echo
    selected=$(ui_choose "UFW Firewall Manager" "${MENU_OPTIONS[@]}") || break

    case "$selected" in
        "Show UFW status")
            show_status
            ;;
        "Open a service port")
            if select_service "Open which service port?"; then
                open_port "$SELECTED_SERVICE"
            fi
            ;;
        "Close a service port")
            if select_service "Close which service port?"; then
                close_port "$SELECTED_SERVICE"
            fi
            ;;
        "Open ALL service ports")
            echo
            if ui_confirm "Open all service ports?"; then
                for svc in "${UFW_SERVICES[@]}"; do
                    open_port "$svc"
                done
            fi
            ;;
        "Close ALL service ports")
            echo
            if ui_confirm "Close all service ports?"; then
                for svc in "${UFW_SERVICES[@]}"; do
                    close_port "$svc"
                done
            fi
            ;;
        "Enable UFW (with SSH)")
            enable_ufw
            ;;
        "Quit")
            echo "Bye."
            exit 0
            ;;
    esac
done
