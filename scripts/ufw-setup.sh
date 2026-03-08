#!/usr/bin/env bash
set -euo pipefail

echo "=== UFW Firewall Manager for Homelab Containers ==="
echo

# Check for UFW
if ! command -v ufw &>/dev/null; then
    echo "Error: ufw is not installed."
    echo "Install with: sudo apt install ufw"
    exit 1
fi

# Service definitions: name, port, protocol
declare -A SERVICES=(
    [postgresql]="5432/tcp"
    [pgadmin]="5050/tcp"
    [caddy]="8080/tcp"
    [mongodb]="27017/tcp"
    [ollama]="11434/tcp"
    [jupyterhub]="8000/tcp"
    [python]="8100/tcp"
    [dashboard]="8090/tcp"
    [caddy-proxy]="8443/tcp"
    [grafana]="3000/tcp"
    [prometheus]="9090/tcp"
)

show_status() {
    echo "--- Current UFW Status ---"
    sudo ufw status numbered 2>/dev/null || echo "(UFW is not active)"
    echo
}

open_port() {
    local service="$1"
    local port="${SERVICES[$service]}"
    echo "Opening $service ($port)..."
    sudo ufw allow "$port" comment "homelab: $service"
    echo "Done."
}

close_port() {
    local service="$1"
    local port="${SERVICES[$service]}"
    echo "Closing $service ($port)..."
    sudo ufw delete allow "$port" 2>/dev/null || echo "Rule not found."
    echo "Done."
}

enable_ufw() {
    echo "Enabling UFW..."
    echo "This will also allow SSH (port 22) to prevent lockouts."
    sudo ufw allow 22/tcp comment "SSH"
    sudo ufw --force enable
    echo "UFW is active."
}

# Main menu
while true; do
    echo
    echo "=== Homelab UFW Manager ==="
    echo
    echo "  1) Show UFW status"
    echo "  2) Open a service port"
    echo "  3) Close a service port"
    echo "  4) Open all service ports"
    echo "  5) Close all service ports"
    echo "  6) Enable UFW (with SSH)"
    echo "  q) Quit"
    echo
    read -rp "Choice: " choice

    case "$choice" in
        1)
            show_status
            ;;
        2)
            echo
            echo "Available services:"
            select service in "${!SERVICES[@]}"; do
                if [ -n "$service" ]; then
                    open_port "$service"
                    break
                fi
            done
            ;;
        3)
            echo
            echo "Available services:"
            select service in "${!SERVICES[@]}"; do
                if [ -n "$service" ]; then
                    close_port "$service"
                    break
                fi
            done
            ;;
        4)
            for service in "${!SERVICES[@]}"; do
                open_port "$service"
            done
            ;;
        5)
            for service in "${!SERVICES[@]}"; do
                close_port "$service"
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
            echo "Invalid choice."
            ;;
    esac
done
