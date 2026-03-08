#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

# --- Service definitions ---

declare -a ALL_SERVICES=(
    "postgresql:postgresql.service:5432:tcp"
    "pgadmin:pgadmin.service:5050:http"
    "caddy:caddy.service:8080:http"
    "node:node.service::none"
    "mongodb:mongodb.service:27017:tcp"
    "ollama:ollama.service:11434:http"
    "jupyterhub:jupyterhub.service:8000:http"
    "python:python.service:8100:http"
    "dashboard:dashboard.service:8090:http"
    "caddy-proxy:caddy-proxy.service:8443:tcp"
    "prometheus:prometheus.service:9090:http"
    "grafana:grafana.service:3000:http"
    "node-exporter:node-exporter.service::none"
    "podman-exporter:podman-exporter.service::none"
)

# Map services to their stack
declare -A SERVICE_STACK=(
    [postgresql]=postgresql [pgadmin]=postgresql
    [caddy]=webserver [node]=webserver
    [mongodb]=mongodb [ollama]=ollama
    [jupyterhub]=jupyterhub [python]=python
    [dashboard]=dashboard
    [caddy-proxy]=caddy-proxy
    [prometheus]=monitoring [grafana]=monitoring [node-exporter]=monitoring [podman-exporter]=monitoring
)

# --- Helpers ---

is_installed() {
    local unit="$1"
    systemctl --user is-enabled "$unit" &>/dev/null 2>&1
}

check_systemd() {
    local unit="$1"
    if systemctl --user is-active "$unit" &>/dev/null; then
        echo "running"
    elif systemctl --user is-enabled "$unit" &>/dev/null 2>&1; then
        echo "stopped"
    else
        echo "not-installed"
    fi
}

check_health() {
    local name="$1"
    if podman healthcheck run "$name" &>/dev/null 2>&1; then
        echo "healthy"
    else
        echo "unhealthy"
    fi
}

check_port() {
    local port="$1"
    local proto="$2"
    local host="localhost"

    if [ "$proto" = "http" ]; then
        if curl -sf --max-time 3 "http://${host}:${port}/" &>/dev/null; then
            echo "reachable"
        else
            echo "unreachable"
        fi
    elif [ "$proto" = "tcp" ]; then
        if timeout 3 bash -c "echo > /dev/tcp/${host}/${port}" 2>/dev/null; then
            echo "reachable"
        else
            echo "unreachable"
        fi
    else
        echo "n/a"
    fi
}

get_memory() {
    local name="$1"
    podman stats --no-stream --format '{{.MemUsage}}' "$name" 2>/dev/null || echo "n/a"
}

print_service() {
    local name="$1" unit="$2" port="$3" proto="$4"

    local status health port_status mem

    status=$(check_systemd "$unit")
    if [ "$status" = "not-installed" ]; then
        return
    fi

    if [ "$status" = "running" ]; then
        health=$(check_health "$name")
        mem=$(get_memory "$name")
        if [ -n "$port" ] && [ "$proto" != "none" ]; then
            port_status=$(check_port "$port" "$proto")
        else
            port_status="n/a"
        fi
    else
        health="-"
        port_status="-"
        mem="-"
    fi

    # Status indicator
    local status_icon health_icon port_icon
    case "$status" in
        running) status_icon="${GREEN}●${NC}" ;;
        stopped) status_icon="${YELLOW}●${NC}" ;;
        *)       status_icon="${RED}●${NC}" ;;
    esac

    case "$health" in
        healthy)   health_icon="${GREEN}✓${NC}" ;;
        unhealthy) health_icon="${RED}✗${NC}" ;;
        *)         health_icon="${DIM}-${NC}" ;;
    esac

    case "$port_status" in
        reachable)   port_icon="${GREEN}✓${NC}" ;;
        unreachable) port_icon="${RED}✗${NC}" ;;
        *)           port_icon="${DIM}-${NC}" ;;
    esac

    local port_display
    if [ -n "$port" ] && [ "$proto" != "none" ]; then
        port_display=":${port}"
    else
        port_display="  -  "
    fi

    printf "  %b %-14s  %b health  %b %-5s  %s\n" \
        "$status_icon" "$name" "$health_icon" "$port_icon" "$port_display" "$mem"
}

# --- Main ---

filter_stack="${1:-}"

echo
echo -e "${BLUE}=== Homelab Containers — Health Check ===${NC}"
echo
printf "  ${DIM}%-2s %-14s  %-8s  %-7s  %s${NC}\n" "" "SERVICE" "HEALTH" "PORT" "MEMORY"
echo -e "  ${DIM}─────────────────────────────────────────────────${NC}"

found=0
for entry in "${ALL_SERVICES[@]}"; do
    IFS=':' read -r name unit port proto <<< "$entry"
    stack="${SERVICE_STACK[$name]}"

    # Filter by stack if specified
    if [ -n "$filter_stack" ] && [ "$stack" != "$filter_stack" ]; then
        continue
    fi

    if is_installed "$unit"; then
        print_service "$name" "$unit" "$port" "$proto"
        found=$((found + 1))
    fi
done

if [ "$found" -eq 0 ]; then
    if [ -n "$filter_stack" ]; then
        echo -e "  ${YELLOW}No services found for stack: ${filter_stack}${NC}"
    else
        echo -e "  ${YELLOW}No services installed${NC}"
    fi
fi

echo
echo -e "  ${DIM}${GREEN}●${NC}${DIM}=running ${YELLOW}●${NC}${DIM}=stopped  ${GREEN}✓${NC}${DIM}=pass ${RED}✗${NC}${DIM}=fail${NC}"
echo
