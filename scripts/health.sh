#!/usr/bin/env bash
# health.sh — Report whether each installed service is running and answering on its port.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

# Service data (SERVICE_INFO, STACK_SERVICES, etc.) defined in lib-ai-engineering-lab.sh
# Build ALL_SERVICES array from shared data: "name:unit:port:protocol"
declare -a ALL_SERVICES=()
for _stack in "${STACK_ORDER[@]}"; do
    IFS=',' read -ra _svcs <<< "${STACK_SERVICES[$_stack]}"
    for _svc in "${_svcs[@]}"; do
        _info="${SERVICE_INFO[$_svc]:-}"
        _name="${_svc%.service}"
        _port="$(service_port "$_svc")"
        _proto="$(service_protocol "$_svc")"
        ALL_SERVICES+=("${_name}:${_svc}:${_port}:${_proto}")
    done
done
unset _stack _svcs _svc _info _name _port _proto

# --- Helpers ---

is_installed() {
    [ "$(service_state "$1")" != "not-installed" ]
}

check_systemd() {
    service_state "$1"
}

check_health() {
    container_health "$1"
}

check_port() {
    local port="$1"
    local proto="$2"
    local host
    host=$(probe_host)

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
    local raw
    raw=$(engine stats --no-stream --format '{{.MemUsage}}' "$name" 2>/dev/null || true)
    if [ -z "$raw" ]; then
        echo "n/a"
        return
    fi
    # Extract just the used portion (before " / ")
    echo "$raw" | awk -F' / ' '{print $1}'
}

get_uptime() {
    local name="$1"
    local started
    started=$(engine inspect --format '{{.State.StartedAt}}' "$name" 2>/dev/null || true)
    if [ -z "$started" ] || [ "$started" = "0001-01-01T00:00:00Z" ]; then
        echo "-"
        return
    fi
    # Calculate human-readable uptime
    local start_epoch now_epoch diff
    start_epoch=$(date -d "$started" +%s 2>/dev/null || true)
    if [ -z "$start_epoch" ]; then
        echo "-"
        return
    fi
    now_epoch=$(date +%s)
    diff=$((now_epoch - start_epoch))

    if [ "$diff" -lt 60 ]; then
        echo "${diff}s"
    elif [ "$diff" -lt 3600 ]; then
        echo "$((diff / 60))m"
    elif [ "$diff" -lt 86400 ]; then
        echo "$((diff / 3600))h $((diff % 3600 / 60))m"
    else
        echo "$((diff / 86400))d $((diff % 86400 / 3600))h"
    fi
}

color_memory() {
    local mem_str="$1"
    if [ "$mem_str" = "n/a" ] || [ "$mem_str" = "-" ]; then
        echo -e "${DIM}${mem_str}${NC}"
        return
    fi
    # Parse numeric value and unit
    local val unit_str
    val=$(echo "$mem_str" | grep -oE '[0-9.]+' | head -1 || true)
    unit_str=$(echo "$mem_str" | grep -oE '[A-Za-z]+' | head -1 || true)
    if [ -z "$val" ]; then
        echo -e "${DIM}${mem_str}${NC}"
        return
    fi
    # Convert to MB for comparison
    local mb
    case "$unit_str" in
        kB|KB|KiB) mb=$(echo "$val" | awk '{printf "%.1f", $1 / 1024}') ;;
        MB|MiB)    mb="$val" ;;
        GB|GiB)    mb=$(echo "$val" | awk '{printf "%.0f", $1 * 1024}') ;;
        *)         mb="0" ;;
    esac
    # Color based on MB value
    local threshold
    threshold=$(echo "$mb" | awk '{print int($1)}')
    if [ "$threshold" -lt 256 ]; then
        echo -e "${GREEN}${mem_str}${NC}"
    elif [ "$threshold" -lt 512 ]; then
        echo -e "${YELLOW}${mem_str}${NC}"
    else
        echo -e "${RED}${mem_str}${NC}"
    fi
}

# Tracking vars for summary
total_installed=0
total_running=0

print_service() {
    local name="$1" unit="$2" port="$3" proto="$4"

    local status health port_status mem uptime

    status=$(check_systemd "$unit")
    if [ "$status" = "not-installed" ]; then
        return
    fi

    total_installed=$((total_installed + 1))

    if [ "$status" = "running" ]; then
        total_running=$((total_running + 1))
        health=$(check_health "$name")
        mem=$(get_memory "$name")
        uptime=$(get_uptime "$name")
        if [ -n "$port" ] && [ "$proto" != "none" ]; then
            port_status=$(check_port "$port" "$proto")
        else
            port_status="n/a"
        fi
    else
        health="-"
        port_status="-"
        mem="-"
        uptime="-"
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

    local colored_mem
    colored_mem=$(color_memory "$mem")

    printf "  %b %-18s  %b health  %b %-6s  %-10b  %s\n" \
        "$status_icon" "$name" "$health_icon" "$port_icon" "$port_display" "$colored_mem" "$uptime"
}

# --- Main ---

filter_stack="${1:-}"

ui_header "AI-LAB — Health Check"

# Without a working runtime every service would read as "not installed";
# say what's actually wrong instead.
case "$(runtime_status)" in
    not-chosen)
        ui_warning "No container runtime is set up, so no stacks are installed."
        echo "    Set one up first: ./ai-engineering-lab.sh → Container runtime → Set up runtime."
        exit 0 ;;
    missing|unsupported)
        problem=$(runtime_problem)
        ui_error "$(head -1 <<< "$problem")"
        echo "    $(tail -1 <<< "$problem")"
        exit 1 ;;
    daemon-down)
        ui_error "Can't read service states: the Docker daemon isn't running."
        if [ "$DOCKER_MODE" = "rootless" ]; then echo "    Start it: systemctl --user start docker"
        else echo "    Start it: sudo systemctl start docker"; fi
        exit 1 ;;
    no-user-systemd)
        ui_error "Can't read service states: no systemd user session."
        echo "    Log in as ${USER:-$(id -un)} directly (SSH or console), not via su or sudo."
        exit 1 ;;
esac
printf "  ${DIM}%-2s %-18s  %-8s  %-8s  %-10s  %s${NC}\n" "" "SERVICE" "HEALTH" "PORT" "MEMORY" "UPTIME"
echo -e "  ${DIM}──────────────────────────────────────────────────────────────${NC}"

for entry in "${ALL_SERVICES[@]}"; do
    IFS=':' read -r name unit port proto <<< "$entry"
    stack="$(service_to_stack "$unit")"

    # Filter by stack if specified
    if [ -n "$filter_stack" ] && [ "$stack" != "$filter_stack" ]; then
        continue
    fi

    if is_installed "$unit"; then
        print_service "$name" "$unit" "$port" "$proto"
    fi
done

if [ "$total_installed" -eq 0 ]; then
    if [ -n "$filter_stack" ]; then
        echo -e "  ${YELLOW}No services found for stack: ${filter_stack}${NC}"
    else
        echo -e "  ${YELLOW}No services installed${NC}"
    fi
fi

echo -e "  ${DIM}──────────────────────────────────────────────────────────────${NC}"

# Summary line
if [ "$total_installed" -gt 0 ]; then
    local_color="${GREEN}"
    if [ "$total_running" -lt "$total_installed" ]; then
        local_color="${YELLOW}"
    fi
    echo -e "  ${local_color}${total_running}/${total_installed} services running${NC}"
fi

echo
echo -e "  ${DIM}${GREEN}●${NC}${DIM}=running ${YELLOW}●${NC}${DIM}=stopped  ${GREEN}✓${NC}${DIM}=pass ${RED}✗${NC}${DIM}=fail  Memory: ${GREEN}<256M${NC} ${YELLOW}<512M${NC} ${RED}>512M${NC}"
echo
refresh_dashboard_status
