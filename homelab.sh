#!/usr/bin/env bash
# homelab.sh — main entry point for Homelab Containers.
#
# Opens an interactive menu to install, manage, back up and remove the
# container stacks on this server. Run it from anywhere:
#
#   ./homelab.sh              open the menu
#   ./homelab.sh --setup      re-run the server setup wizard
#   ./homelab.sh --help       show usage
#   ./homelab.sh --version    show the version
#
# Environment:
#   NO_COLOR=1        plain output without colors
#   HOMELAB_NO_GUM=1  use the plain numbered menus even if gum is installed
set -euo pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "homelab.sh needs bash 4 or newer (Ubuntu 24.04 ships bash 5)." >&2
    exit 1
fi

# Resolve symlinks so a link such as ~/bin/homelab -> repo/homelab.sh works.
PROJECT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
SCRIPT_DIR="$PROJECT_DIR/scripts"
QUADLET_DIR="$HOME/.config/containers/systemd"
REPO_URL="https://github.com/orue/homelab-containers"

homelab_version() {
    local v
    v="$(cat "$PROJECT_DIR/VERSION" 2>/dev/null || echo "unknown")"
    if [ -d "$PROJECT_DIR/.git" ] && command -v git &>/dev/null; then
        local rev
        rev="$(git -C "$PROJECT_DIR" describe --tags --always --dirty 2>/dev/null || true)"
        [ -n "$rev" ] && [ "$rev" != "v$v" ] && v="$v ($rev)"
    fi
    echo "$v"
}

usage() {
    cat <<EOF
Homelab Containers — container stacks for a home server (Podman or Docker).

Usage: ./homelab.sh [option]

Options:
  (none)         Open the interactive menu
  --setup        Re-run the server setup wizard (single or multi-server)
  -h, --help     Show this help
  -V, --version  Show the version

Environment:
  NO_COLOR=1        Disable colors
  HOMELAB_NO_GUM=1  Use plain numbered menus even if gum is installed

Docs: $REPO_URL
EOF
}

# Flags that don't need the library are handled first, so they stay fast.
case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    -V|--version) echo "Homelab Containers $(homelab_version)"; exit 0 ;;
    ""|--setup) ;;
    *) echo "Unknown option: $1" >&2; echo >&2; usage >&2; exit 2 ;;
esac

# shellcheck source=scripts/lib-homelab.sh
source "$SCRIPT_DIR/lib-homelab.sh"

HOMELAB_VERSION="$(homelab_version)"

# ──────────────────────────────────────────────────────────────
# Small helpers
# ──────────────────────────────────────────────────────────────

clear_screen() { clear 2>/dev/null || printf '\n\n'; }

quit() { echo; echo "  Bye."; exit 0; }

# Read one line from the terminal. Quits cleanly on end of input (Ctrl+D).
read_line() {
    local prompt="$1" __var="$2" __val=""
    if ! read -rp "$prompt" __val; then
        quit
    fi
    printf -v "$__var" '%s' "$__val"
}

# Run a sub-script or function and report the result. A failure or Ctrl+C
# in the step returns to the menu instead of closing it.
run_step() {
    local rc=0
    trap 'true' INT
    "$@" || rc=$?
    trap - INT
    echo
    case "$rc" in
        0) ui_success "Done." ;;
        130) ui_warning "Cancelled." ;;
        *) ui_error "Finished with errors (exit code $rc). See the output above." ;;
    esac
}

# Pick one entry from a list. Sets PICK to the 0-based index.
# Returns 1 when the user goes back (Esc in gum, "b" in plain mode).
# "q" quits the program from any list.
# Usage: pick "Header" "Option 1" "Option 2" ... && echo "${PICK}"
PICK=-1
WENT_BACK=false
pick() {
    local header="$1"; shift
    local -a opts=("$@")
    local n=${#opts[@]} i
    PICK=-1

    if [ "$HAS_GUM" = true ]; then
        local sel
        sel=$(printf '%s\n' "${opts[@]}" | gum choose \
            --header="$header  (Esc to go back)" --height=$((n + 2))) || { WENT_BACK=true; return 1; }
        for (( i=0; i<n; i++ )); do
            [ "${opts[$i]}" = "$sel" ] && { PICK=$i; return 0; }
        done
        return 1
    fi

    echo
    echo -e "  ${BOLD}${header}${NC}"
    echo
    for (( i=0; i<n; i++ )); do
        printf "   ${CYAN}%2d${NC}) %b\n" "$((i + 1))" "${opts[$i]}"
    done
    echo
    echo -e "    ${CYAN}b${NC}) Back    ${CYAN}q${NC}) Quit"
    echo
    local choice
    while true; do
        read_line "  Choose [1-$n, b, q]: " choice
        case "$choice" in
            b|B) WENT_BACK=true; return 1 ;;
            q|Q) quit ;;
        esac
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ]; then
            PICK=$((choice - 1))
            return 0
        fi
        echo -e "  ${YELLOW}!${NC} \"$choice\" is not an option. Enter a number from 1 to $n, b or q."
    done
}

# Plain mode doesn't strip ANSI codes from option labels; gum does not render
# them in a list. Keep labels plain and mark destructive ones in text.
DESTRUCTIVE_TAG="(destructive)"

# ──────────────────────────────────────────────────────────────
# Service state — one batched query per screen instead of one
# call per service, so redrawing the menu stays fast.
# ──────────────────────────────────────────────────────────────

declare -A SVC_STATE=()   # unit -> running | stopped | failed (absent = not installed)
STATES_KNOWN=true

all_service_units() {
    local stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do echo "$svc"; done
    done
}

# Rootful Docker before the docker group applies: every call needs sudo.
docker_needs_sudo() {
    [ "$DOCKER_MODE" != "rootless" ] && [ -S /var/run/docker.sock ] && [ ! -w /var/run/docker.sock ]
}

# Usage: refresh_states [--no-sudo]
# --no-sudo leaves states unknown rather than prompting for a password.
refresh_states() {
    SVC_STATE=()
    STATES_KNOWN=true
    if is_docker; then
        command -v docker &>/dev/null || return 0
        if [ "${1:-}" = "--no-sudo" ] && docker_needs_sudo; then
            STATES_KNOWN=false
            return 0
        fi
        local name state
        while IFS=$'\t' read -r name state; do
            [ -n "$name" ] || continue
            case "$state" in
                running) SVC_STATE["$name.service"]=running ;;
                restarting|dead) SVC_STATE["$name.service"]=failed ;;
                *) SVC_STATE["$name.service"]=stopped ;;
            esac
        done < <(engine ps -a --format '{{.Names}}	{{.State}}' 2>/dev/null || true)
    else
        command -v systemctl &>/dev/null || return 0
        local -a units
        mapfile -t units < <(all_service_units)
        local key val id="" load="" active=""
        while IFS='=' read -r key val; do
            case "$key" in
                Id) id="$val" ;;
                LoadState) load="$val" ;;
                ActiveState) active="$val" ;;
                "")
                    if [ -n "$id" ] && [ "$load" = "loaded" ]; then
                        case "$active" in
                            active|reloading|activating) SVC_STATE["$id"]=running ;;
                            failed) SVC_STATE["$id"]=failed ;;
                            *) SVC_STATE["$id"]=stopped ;;
                        esac
                    fi
                    id="" load="" active=""
                    ;;
            esac
        done < <(systemctl --user show -p Id,LoadState,ActiveState "${units[@]}" 2>/dev/null || true; echo)
    fi
}

stack_installed() {
    local svc
    local -a svcs
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$1]}"
    for svc in "${svcs[@]}"; do
        [ -n "${SVC_STATE[$svc]:-}" ] && return 0
    done
    return 1
}

state_icon() {
    case "${SVC_STATE[$1]:-}" in
        running) echo -e "${GREEN}●${NC}" ;;
        failed) echo -e "${RED}✗${NC}" ;;
        *) echo -e "${YELLOW}○${NC}" ;;
    esac
}

# ──────────────────────────────────────────────────────────────
# Header / status area
# ──────────────────────────────────────────────────────────────

# Values that don't change while the menu is open, read once.
_HOST="" _IP="" _OS="" _RUNTIME_LABEL="" _USER=""
cache_host_info() {
    [ -n "$_HOST" ] && return 0
    _HOST=$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo "localhost")
    _IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
    # shellcheck disable=SC1091
    _OS=$( (. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-}") || true)
    _OS="${_OS:-$(uname -s)}"
    _RUNTIME_LABEL=$(runtime_label)
    _USER="${USER:-$(id -un)}"
}

# One line of dependency checks, plus a hint for each problem.
print_checks() {
    local -a parts=() hints=()
    local ok="${GREEN}✓${NC}" warn="${YELLOW}!${NC}" fail="${RED}✗${NC}"

    if is_docker; then
        if ! command -v docker &>/dev/null; then
            parts+=("$fail Docker not installed"); hints+=("Install it: ./scripts/setup-docker.sh")
        elif [ "$DOCKER_MODE" = "rootless" ]; then
            if [ -S "${HOMELAB_DOCKER_SOCK:-}" ]; then parts+=("$ok Docker running")
            else parts+=("$fail Docker not running"); hints+=("Start it: systemctl --user start docker"); fi
        elif [ ! -S /var/run/docker.sock ]; then
            parts+=("$fail Docker not running"); hints+=("Start it: sudo systemctl start docker")
        elif docker_needs_sudo; then
            parts+=("$warn Docker needs sudo"); hints+=("Log out and back in so your docker group membership applies")
        else
            parts+=("$ok Docker running")
        fi
    else
        if command -v podman &>/dev/null; then parts+=("$ok Podman")
        else parts+=("$fail Podman not installed"); hints+=("Install it: ./scripts/setup-podman.sh"); fi
    fi

    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        if [ -e "/var/lib/systemd/linger/$_USER" ]; then parts+=("$ok lingering")
        else parts+=("$fail lingering off"); hints+=("Services won't start at boot: sudo loginctl enable-linger $_USER"); fi
    fi

    if [ ! -f "$HOMELAB_ENV_FILE" ]; then
        parts+=("$warn no .env"); hints+=("Create your settings file: choose \"Edit settings (.env)\"")
    elif grep -q '=changeme_' "$HOMELAB_ENV_FILE" 2>/dev/null; then
        parts+=("$warn default passwords"); hints+=("Replace the changeme_* values: choose \"Edit settings (.env)\"")
    else
        parts+=("$ok .env")
    fi

    if [ "$HAS_GUM" = true ]; then parts+=("$ok gum")
    else parts+=("${DIM}· gum not installed (optional)${NC}"); fi

    local line="" p
    for p in "${parts[@]}"; do line+="${p}   "; done
    echo -e "  ${BOLD}Checks${NC}    ${line}"
    for p in "${hints[@]}"; do echo -e "            ${DIM}→ ${p}${NC}"; done
}

print_server_layout() {
    [ "${DEPLOYMENT_MODE:-single}" = "multi" ] || return 0
    echo -e "  ${BOLD}Servers${NC}"
    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local name_var="SERVER_${i}_NAME" ip_var="SERVER_${i}_IP" stacks_var="SERVER_${i}_STACKS"
        local marker=""
        [ "${!name_var}" = "$THIS_SERVER" ] && marker="  ${GREEN}← this server${NC}"
        local -a keys=() names=()
        IFS=',' read -ra keys <<< "${!stacks_var}"
        local sk
        for sk in "${keys[@]}"; do names+=("${STACK_NAMES[$sk]:-$sk}"); done
        local joined
        joined=$(IFS=','; echo "${names[*]}")
        printf "    %-14s %-16s" "${!name_var}" "${!ip_var}"
        echo -e "${DIM}${joined//,/, }${NC}${marker}"
    done
}

# Installed services in three columns.
print_services() {
    if [ "$STATES_KNOWN" = false ]; then
        echo -e "  ${BOLD}Services${NC}  ${DIM}unknown until Docker works without sudo (see Checks)${NC}"
        return
    fi

    local -a items=()
    local running=0 stopped=0 failed=0 stacks=0 stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        stacks=$((stacks + 1))
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            case "${SVC_STATE[$svc]:-}" in
                running) running=$((running + 1)) ;;
                failed) failed=$((failed + 1)) ;;
                stopped) stopped=$((stopped + 1)) ;;
                *) continue ;;
            esac
            local label port
            label="$(service_display_name "$svc")"
            port="$(service_port "$svc")"
            items+=("$(state_icon "$svc")|${label}|${port}")
        done
    done

    if [ "$stacks" -eq 0 ]; then
        echo -e "  ${BOLD}Services${NC}  ${DIM}no stacks installed yet — start with \"Install a stack\"${NC}"
        return
    fi

    local summary="${running} running"
    [ "$stopped" -gt 0 ] && summary+=", ${stopped} stopped"
    [ "$failed" -gt 0 ] && summary+=", ${RED}${failed} failed${NC}${DIM}"
    echo -e "  ${BOLD}Services${NC}  ${DIM}${summary} · ${stacks} of ${#STACK_ORDER[@]} stacks installed${NC}"
    echo -e "            ${DIM}${GREEN}●${NC}${DIM} running  ${YELLOW}○${NC}${DIM} stopped  ${RED}✗${NC}${DIM} failed${NC}"

    local i col
    for (( i=0; i<${#items[@]}; i+=3 )); do
        local row="           "
        for col in 0 1 2; do
            local idx=$((i + col))
            [ "$idx" -lt "${#items[@]}" ] || break
            local icon label port text
            IFS='|' read -r icon label port <<< "${items[$idx]}"
            text="$label"
            [ -n "$port" ] && text+=" :$port"
            row+="$(printf ' %b %-22s' "$icon" "$text")"
        done
        echo -e "$row"
    done
}

print_header() {
    cache_host_info
    load_config 2>/dev/null || true
    local mode="single server"
    [ "${DEPLOYMENT_MODE:-single}" = "multi" ] && mode="multi-server (this is ${THIS_SERVER})"
    local host="$_HOST"
    [ -n "$_IP" ] && host+=" ($_IP)"

    echo
    echo -e "  ${CYAN}┬ ┬┌─┐┌┬┐┌─┐┬  ┌─┐┌┐ ${NC}  ${BOLD}Homelab Containers${NC} ${DIM}${HOMELAB_VERSION}${NC}"
    echo -e "  ${CYAN}├─┤│ ││││├┤ │  ├─┤├┴┐${NC}  ${host} ${DIM}·${NC} ${_OS}"
    echo -e "  ${CYAN}┴ ┴└─┘┴ ┴└─┘┴─┘┴ ┴└─┘${NC}  ${_RUNTIME_LABEL} ${DIM}·${NC} ${mode}"
    echo
    print_checks
    echo
    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        print_server_layout
        echo
    fi
    print_services
    echo
}

# ──────────────────────────────────────────────────────────────
# Full prerequisite check (startup and "Container runtime" menu)
# ──────────────────────────────────────────────────────────────

check_prerequisites() {
    local ok=true

    if is_docker; then
        if command -v docker &>/dev/null; then
            ui_success "$(runtime_label)"
        else
            ui_error "Docker not installed — run ./scripts/setup-docker.sh"
            ok=false
        fi
        if engine info &>/dev/null; then
            ui_success "Docker daemon reachable"
        else
            ui_error "Docker daemon not reachable"
            ok=false
        fi
        if engine compose version &>/dev/null; then
            ui_success "docker compose plugin"
        else
            ui_error "docker compose plugin missing"
            ok=false
        fi
    else
        if command -v podman &>/dev/null; then
            ui_success "Podman $(podman --version | awk '{print $3}')"
        else
            ui_error "Podman not installed — run ./scripts/setup-podman.sh"
            ok=false
        fi
    fi

    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        if loginctl show-user "${USER:-$(id -un)}" 2>/dev/null | grep -q "Linger=yes"; then
            ui_success "User lingering enabled"
        else
            ui_error "User lingering not enabled — run: sudo loginctl enable-linger ${USER:-$(id -un)}"
            ok=false
        fi
    fi

    if ! is_docker && command -v podman &>/dev/null; then
        if systemctl --user is-active podman.socket &>/dev/null; then
            ui_success "Podman socket active"
        else
            ui_warning "Podman socket not active — run: systemctl --user enable --now podman.socket"
        fi
        if systemctl --user is-enabled podman-auto-update.timer &>/dev/null; then
            ui_success "Auto-update timer enabled"
        elif systemctl --user enable --now podman-auto-update.timer &>/dev/null; then
            ui_success "Auto-update timer enabled (just now)"
        else
            ui_warning "Auto-update timer not enabled — run: systemctl --user enable --now podman-auto-update.timer"
        fi
    fi

    mkdir -p "$QUADLET_DIR"

    if [ -f "$HOMELAB_ENV_FILE" ]; then
        ui_success "Settings file found ($HOMELAB_ENV_FILE)"
        validate_env "$HOMELAB_ENV_FILE"
    else
        ui_warning "No settings file yet — choose \"Edit settings (.env)\" to create it"
    fi

    [ "$ok" = true ]
}

# ──────────────────────────────────────────────────────────────
# Actions
# ──────────────────────────────────────────────────────────────

# Label for a stack in a list: name, description, install/assignment state.
stack_label() {
    local stack="$1"
    local label
    label=$(printf '%-16s %s' "${STACK_NAMES[$stack]}" "${STACK_DESCRIPTIONS[$stack]:-}")
    if stack_installed "$stack"; then
        label+="  [installed]"
    fi
    if [ "${DEPLOYMENT_MODE:-single}" = "multi" ] && ! is_local_stack "$stack"; then
        label+="  [assigned to $(stack_server_name "$stack")]"
    fi
    echo "$label"
}

stack_server_name() {
    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local stacks_var="SERVER_${i}_STACKS" name_var="SERVER_${i}_NAME"
        if [[ ",${!stacks_var}," == *",$1,"* ]]; then
            echo "${!name_var}"; return
        fi
    done
    echo "no server"
}

install_stack_menu() {
    load_config 2>/dev/null || true
    local -a labels=()
    local stack
    for stack in "${STACK_ORDER[@]}"; do labels+=("$(stack_label "$stack")"); done
    pick "Install which stack?" "${labels[@]}" || return 0
    stack="${STACK_ORDER[$PICK]}"
    echo
    run_step "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
}

install_all() {
    load_config 2>/dev/null || true
    local -a todo=()
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        is_local_stack "$stack" && todo+=("$stack")
    done
    if [ ${#todo[@]} -eq 0 ]; then
        ui_warning "No stacks are assigned to this server. Choose \"Configure servers\" to assign some."
        return 0
    fi

    echo -e "  ${BOLD}These stacks will be installed on this server:${NC}"
    for stack in "${todo[@]}"; do echo "    • ${STACK_NAMES[$stack]}"; done
    echo
    ui_confirm "Install ${#todo[@]} stacks?" || { echo "  Cancelled."; return 0; }

    local -a failed=()
    local rc
    trap 'true' INT
    for stack in "${todo[@]}"; do
        echo
        ui_section "── ${STACK_NAMES[$stack]} ──"
        rc=0
        "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}" || rc=$?
        [ "$rc" -eq 130 ] && { failed+=("${STACK_NAMES[$stack]} (cancelled)"); break; }
        [ "$rc" -ne 0 ] && failed+=("${STACK_NAMES[$stack]}")
    done
    trap - INT

    echo
    if [ ${#failed[@]} -eq 0 ]; then
        ui_success "All ${#todo[@]} stacks installed."
    else
        ui_error "Some stacks did not install: ${failed[*]}"
        echo -e "    ${DIM}Scroll up for the errors, fix them, then install those stacks again.${NC}"
    fi
}

# Stop a stack and remove its definitions; volumes and images stay.
remove_stack_keep_data() {
    local key="$1"
    local -a services quadlet_files config_files
    IFS=',' read -ra services <<< "${STACK_SERVICES[$key]}"
    IFS=',' read -ra quadlet_files <<< "${STACK_QUADLETS[$key]}"
    IFS=',' read -ra config_files <<< "${STACK_CONFIG_FILES[$key]:-}"

    echo "Removing ${STACK_NAMES[$key]}..."
    if is_docker; then
        if [ -d "$COMPOSE_DEPLOY_DIR/$key" ]; then
            compose_cmd "$key" down --remove-orphans 2>/dev/null || true
            rm -rf "${COMPOSE_DEPLOY_DIR:?}/$key"
        fi
    else
        local svc f
        for svc in "${services[@]}"; do
            echo "  Stopping $svc..."
            systemctl --user stop "$svc" 2>/dev/null || true
        done
        for f in "${quadlet_files[@]}" "${config_files[@]}"; do
            [ -n "$f" ] && rm -f "${QUADLET_DIR:?}/$f"
        done
        systemctl --user daemon-reload
    fi
    ui_success "${STACK_NAMES[$key]} removed. Its volumes and images are kept — install it again to pick up the data."
}

remove_stack_menu() {
    local -a labels=() keys=()
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        if stack_installed "$stack"; then
            labels+=("${STACK_NAMES[$stack]}")
            keys+=("$stack")
        fi
    done
    if [ ${#keys[@]} -eq 0 ]; then
        ui_warning "No stacks are installed."
        return 0
    fi

    pick "Remove which stack?" "${labels[@]}" || return 0
    local key="${keys[$PICK]}" name="${labels[$PICK]}"

    pick "How should ${name} be removed?" \
        "Keep data — stop it and remove its containers; volumes and images stay" \
        "Delete everything — also delete its volumes and images $DESTRUCTIVE_TAG" || return 0
    echo
    if [ "$PICK" -eq 0 ]; then
        ui_confirm "Remove ${name}? Its data is kept." || { echo "  Cancelled."; return 0; }
        run_step remove_stack_keep_data "$key"
    else
        # destroy_stack shows what will be deleted and asks before deleting.
        run_step destroy_stack "$key"
    fi
}

restart_menu() {
    local -a names=() units=()
    local svc
    while IFS= read -r svc; do
        if [ -n "${SVC_STATE[$svc]:-}" ]; then
            names+=("$(service_display_name "$svc")")
            units+=("$svc")
        fi
    done < <(all_service_units)
    if [ ${#names[@]} -eq 0 ]; then
        ui_warning "No services are installed."
        return 0
    fi

    pick "Restart which service?" "${names[@]}" "All services" || return 0
    local -a targets
    if [ "$PICK" -eq ${#names[@]} ]; then
        targets=("${!units[@]}")
    else
        targets=("$PICK")
    fi

    echo
    local i errors=0
    for i in "${targets[@]}"; do
        if service_ctl restart "${units[$i]}" &>/dev/null; then
            ui_success "${names[$i]} restarted"
        else
            ui_error "${names[$i]} failed to restart — check \"View service logs\""
            errors=$((errors + 1))
        fi
    done
    return "$errors"
}

show_service_urls() {
    ui_section "Service URLs"
    echo

    local has_proxy=false proxy_domain="homelab.local"
    if stack_installed "caddy-proxy"; then
        has_proxy=true
        local pd
        pd=$(grep '^PROXY_DOMAIN=' "$HOMELAB_ENV_FILE" 2>/dev/null | cut -d'=' -f2 || true)
        proxy_domain="${pd:-homelab.local}"
    fi

    local -A subdomain=(
        [pgadmin.service]="pgadmin" [jupyterhub.service]="jupyter" [caddy.service]="web"
        [ollama.service]="ollama" [python.service]="python" [dashboard.service]="dashboard"
        [grafana.service]="grafana" [prometheus.service]="prometheus"
    )

    if [ "$has_proxy" = true ]; then
        printf "  ${DIM}  %-16s  %-30s  %s${NC}\n" "SERVICE" "DIRECT" "HTTPS"
    else
        printf "  ${DIM}  %-16s  %s${NC}\n" "SERVICE" "URL"
    fi

    local found=0 stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            local port proto name url
            port=$(service_port "$svc")
            proto=$(service_protocol "$svc")
            if [ -z "$port" ] || [ "$proto" = "none" ]; then continue; fi
            name=$(service_display_name "$svc")
            if [ "$proto" = "http" ]; then url="http://localhost:${port}"; else url="localhost:${port}"; fi
            if [ "$has_proxy" = true ]; then
                local https="-"
                [ -n "${subdomain[$svc]:-}" ] && https="https://${subdomain[$svc]}.${proxy_domain}:8443"
                printf "  %b %-16s  %-30s  %s\n" "$(state_icon "$svc")" "$name" "$url" "$https"
            else
                printf "  %b %-16s  %s\n" "$(state_icon "$svc")" "$name" "$url"
            fi
            found=$((found + 1))
        done
    done

    if [ "$found" -eq 0 ]; then
        ui_warning "No installed service has a web or network address."
    fi
    echo
    local ip_hint="this server's IP"
    [ -n "$_IP" ] && ip_hint="$_IP"
    echo -e "  ${DIM}From another machine, replace 'localhost' with ${ip_hint}.${NC}"
}

show_resource_usage() {
    ui_section "Resource usage"
    echo
    local disk_used disk_avail disk_pct mem_total mem_used
    read -r disk_used disk_avail disk_pct < <(df -h / 2>/dev/null | awk 'NR==2{print $3, $4, $5}') || true
    read -r mem_total mem_used < <(free -h 2>/dev/null | awk '/Mem:/{print $2, $3}') || true

    local df_out images_size="" volumes_size=""
    df_out=$(engine system df 2>/dev/null || true)
    if [ -n "$df_out" ]; then
        images_size=$(awk '/^Images/{print $4}' <<< "$df_out")
        # "Local Volumes" is two words, so SIZE is field 5.
        volumes_size=$(awk '/^Local Volumes/{print $5}' <<< "$df_out")
    fi

    printf "  ${DIM}%-20s  %-14s  %s${NC}\n" "RESOURCE" "USED" "TOTAL / FREE"
    printf "  %-20s  %-14s  %s free\n" "Disk (/)" "${disk_used:-?} (${disk_pct:-?})" "${disk_avail:-?}"
    printf "  %-20s  %-14s  %s total\n" "Memory" "${mem_used:-?}" "${mem_total:-?}"
    [ -n "$images_size" ] && printf "  %-20s  %s\n" "Container images" "$images_size"
    [ -n "$volumes_size" ] && printf "  %-20s  %s\n" "Volumes" "$volumes_size"

    # Per-volume sizes from one `system df -v` (works for Podman and both
    # Docker modes; volume mountpoints aren't readable under rootful Docker).
    echo
    ui_section "Volumes by stack"
    local -A vol_size=()
    local name size
    while read -r name size; do
        [ -n "$name" ] && vol_size["$name"]="$size"
    done < <(engine system df -v 2>/dev/null | awk '
        /^Local Volumes space usage/ {section=1; next}
        section && /^VOLUME NAME/ {rows=1; next}
        rows && NF==0 {exit}
        rows {print $1, $NF}' || true)

    local stack vol any=false
    local -a vols
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" || continue
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        local list=""
        for vol in "${vols[@]}"; do
            [ -n "${vol_size[$vol]:-}" ] && list+="${vol} (${vol_size[$vol]}), "
        done
        if [ -n "$list" ]; then
            any=true
            printf "  %-20s  %s\n" "${STACK_NAMES[$stack]}" "${list%, }"
        fi
    done
    [ "$any" = true ] || echo -e "  ${DIM}No volumes found.${NC}"
}

view_service_logs() {
    local -a names=() units=()
    local svc
    while IFS= read -r svc; do
        if [ -n "${SVC_STATE[$svc]:-}" ]; then
            names+=("$(service_display_name "$svc")")
            units+=("$svc")
        fi
    done < <(all_service_units)
    if [ ${#names[@]} -eq 0 ]; then
        ui_warning "No services are installed."
        return 0
    fi

    pick "View logs for which service?" "${names[@]}" || return 0
    local unit="${units[$PICK]}"

    echo
    echo -e "  ${DIM}Last 50 lines of ${names[$PICK]}:${NC}"
    echo -e "  ${DIM}──────────────────────────────────────────────────${NC}"
    if is_docker; then
        engine logs --tail 50 "$(svc_container "$unit")" 2>&1 || ui_warning "No logs available"
    else
        journalctl --user -u "$unit" -n 50 --no-pager 2>/dev/null || ui_warning "No logs available"
    fi
    echo -e "  ${DIM}──────────────────────────────────────────────────${NC}"
    echo
    if ui_confirm "Follow new log lines live? (Ctrl+C stops)"; then
        trap 'true' INT
        if is_docker; then
            engine logs -f --tail 0 "$(svc_container "$unit")" 2>&1 || true
        else
            journalctl --user -u "$unit" -f 2>/dev/null || true
        fi
        trap - INT
    fi
}

edit_env() {
    if [ ! -f "$HOMELAB_ENV_FILE" ]; then
        echo "  No settings file yet. Creating it from the template..."
        mkdir -p "$(dirname "$HOMELAB_ENV_FILE")"
        cp "$PROJECT_DIR/.env.example" "$HOMELAB_ENV_FILE"
        chmod 600 "$HOMELAB_ENV_FILE"
        ui_success "Created $HOMELAB_ENV_FILE"
        echo -e "  ${DIM}Replace every changeme_* password before installing stacks.${NC}"
        echo
    fi

    local editor="${VISUAL:-${EDITOR:-}}"
    if [ -z "$editor" ]; then
        local e
        for e in nano vim vi; do
            command -v "$e" &>/dev/null && { editor="$e"; break; }
        done
    fi
    if [ -z "$editor" ]; then
        ui_error "No text editor found. Set \$EDITOR, or edit $HOMELAB_ENV_FILE by hand."
        return 1
    fi
    echo -e "  ${DIM}Opening $HOMELAB_ENV_FILE in $editor...${NC}"
    # $editor may include arguments (e.g. "code --wait").
    # shellcheck disable=SC2086
    $editor "$HOMELAB_ENV_FILE"
    echo
    echo -e "  ${DIM}Running stacks pick up changes after a restart (\"Restart a service\").${NC}"
}

runtime_menu() {
    local rt="Podman"
    is_docker && rt="Docker"
    echo -e "  Current runtime: ${BOLD}$(runtime_label)${NC}"
    pick "Container runtime" \
        "Check / repair ${rt} setup" \
        "Update ${rt} packages" \
        "Switch runtime (Podman ⇄ Docker) — backs up, removes and reinstalls all stacks $DESTRUCTIVE_TAG" || return 0
    echo
    case "$PICK" in
        0)
            check_prerequisites || true
            echo
            if ui_confirm "Run the full ${rt} setup script?"; then
                run_step "$SCRIPT_DIR/setup-${HOMELAB_RUNTIME}.sh"
            fi
            ;;
        1) run_step "$SCRIPT_DIR/update-runtime.sh" ;;
        2)
            run_step "$SCRIPT_DIR/switch-runtime.sh"
            ui_pause
            # The runtime may have changed under this process; start fresh.
            exec "$PROJECT_DIR/homelab.sh"
            ;;
    esac
}

# Destructive sub-scripts ask their own detailed questions; this extra
# confirmation makes sure nobody gets there by a slip of the arrow key.
confirm_then() {
    local question="$1"; shift
    if ui_confirm "$question"; then
        echo
        run_step "$@"
    else
        echo "  Cancelled."
    fi
}

show_about() {
    cache_host_info
    ui_section "Homelab Containers $HOMELAB_VERSION"
    echo
    printf "  %-16s %s\n" "Project folder" "$PROJECT_DIR"
    printf "  %-16s %s\n" "Runtime" "$_RUNTIME_LABEL"
    printf "  %-16s %s\n" "Settings (.env)" "$HOMELAB_ENV_FILE"
    printf "  %-16s %s\n" "Server config" "$HOMELAB_CONF"
    is_docker && printf "  %-16s %s\n" "Compose projects" "$COMPOSE_DEPLOY_DIR"
    is_docker || printf "  %-16s %s\n" "Quadlets" "$QUADLET_DIR"
    printf "  %-16s %s\n" "Docs" "$REPO_URL"
}

# ──────────────────────────────────────────────────────────────
# Main menu
# ──────────────────────────────────────────────────────────────

# Entries are "key|label|help". Keys starting with "#" are group headings.
MENU=(
    "#|Stacks|"
    "install|Install a stack|Pick one stack and install or reinstall it."
    "install_all|Install all stacks for this server|Install every stack assigned to this server (all of them on a single server)."
    "remove|Remove a stack|Remove one stack. Choose whether to keep its data (volumes) or delete it."
    "#|Services|"
    "health|Health check|Show each service's state, health check and port in a table."
    "urls|Service URLs|List the web and network addresses of the installed services."
    "logs|View service logs|Show the last 50 log lines of a service, then optionally follow them live."
    "restart|Restart a service|Restart one service or all of them, e.g. after editing .env."
    "resources|Resource usage|Show disk, memory, image and volume usage."
    "#|Maintenance|"
    "update|Update containers|Re-pull the pinned image versions and restart what changed."
    "upgrade|Upgrade images to the latest versions|Look up the newest image versions, update the pinned tags and restart."
    "backup|Back up volumes|Save stack volumes to .tar.gz archives (e.g. on an external drive)."
    "env|Edit settings (.env)|Open the settings file (passwords, domains). Creates it from the template if missing."
    "#|System|"
    "servers|Configure servers|Choose single- or multi-server mode and which stacks run on which server."
    "migrate|Migrate a stack to another server|Move a stack and its data to another server over SSH."
    "firewall|Firewall (UFW)|Open or close the stack ports in the UFW firewall."
    "runtime|Container runtime|Check or repair Podman/Docker, update it, or switch between them."
    "#|Danger zone|"
    "restore|Restore volumes from backup $DESTRUCTIVE_TAG|Replace a stack's current data with a backup archive."
    "reset|Reset lab: remove ALL stacks $DESTRUCTIVE_TAG|Remove every stack on this server to start over; optionally all runtime data."
    "os|Upgrade Ubuntu release $DESTRUCTIVE_TAG|Upgrade to the next Ubuntu release. Stops all stacks and reboots."
    "#|Help|"
    "help|Help|Show what each option does (this list)."
    "about|About / version|Show the version, runtime and where settings are stored."
    "quit|Quit|Leave the menu. Your services keep running."
)

show_help() {
    ui_section "What each option does"
    local entry key label help
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label help <<< "$entry"
        if [ "$key" = "#" ]; then
            echo
            echo -e "  ${BOLD}${label}${NC}"
        else
            echo "    $label"
            echo -e "        ${DIM}${help}${NC}"
        fi
    done
    echo
    echo -e "  ${DIM}Keys: arrows/Enter to choose, Esc to go back (with gum); otherwise type the number, b or q.${NC}"
    echo -e "  ${DIM}Every option is also a script in scripts/ you can run directly. Docs: ${REPO_URL}${NC}"
}

handle_action() {
    case "$1" in
        install) install_stack_menu ;;
        install_all) install_all ;;
        remove) remove_stack_menu ;;
        health) run_step "$SCRIPT_DIR/health.sh" ;;
        urls) show_service_urls ;;
        logs) view_service_logs ;;
        restart) run_step restart_menu ;;
        resources) show_resource_usage ;;
        update) run_step "$SCRIPT_DIR/update.sh" ;;
        upgrade) run_step "$SCRIPT_DIR/upgrade.sh" ;;
        backup) run_step "$SCRIPT_DIR/backup.sh" ;;
        env) run_step edit_env ;;
        servers) run_step "$SCRIPT_DIR/setup-servers.sh" ;;
        migrate) run_step "$SCRIPT_DIR/migrate.sh" ;;
        firewall) run_step "$SCRIPT_DIR/ufw-setup.sh" ;;
        runtime) runtime_menu ;;
        restore) confirm_then "Restoring replaces the current data of the stacks you pick. Continue?" "$SCRIPT_DIR/restore.sh" ;;
        reset) confirm_then "This removes every stack on this server. Continue?" "$SCRIPT_DIR/reset.sh" ;;
        os) confirm_then "This upgrades Ubuntu, stops all stacks and reboots the server. Continue?" "$SCRIPT_DIR/upgrade-os.sh" ;;
        help) show_help ;;
        about) show_about ;;
        quit) quit ;;
    esac
}

# The chosen main-menu action. Set by choose_action_gum / choose_action_plain.
ACTION_KEY="" ACTION_LABEL=""

# Gum: one arrow-key list; choosing a group heading just asks again.
# Returns non-zero on Esc.
choose_action_gum() {
    local -a labels=() keys=() names=() args=()
    local entry key label
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label _ <<< "$entry"
        if [ "$key" = "#" ]; then
            labels+=("── ${label} ──")
        else
            labels+=("   ${label}")
        fi
        keys+=("$key")
        names+=("$label")
    done
    # Put the cursor back on the last action.
    [ -n "$ACTION_LABEL" ] && args+=(--selected="   ${ACTION_LABEL}")
    local sel i
    while true; do
        sel=$(printf '%s\n' "${labels[@]}" | gum choose "${args[@]}" \
            --header="What would you like to do?  (Esc to quit)" \
            --height="${#labels[@]}") || return 1
        for (( i=0; i<${#labels[@]}; i++ )); do
            if [ "${labels[$i]}" = "$sel" ] && [ "${keys[$i]}" != "#" ]; then
                ACTION_KEY="${keys[$i]}"
                ACTION_LABEL="${names[$i]}"
                return 0
            fi
        done
    done
}

# Plain: numbered list with group headings; asks again on bad input.
choose_action_plain() {
    local -a keys=() names=()
    local entry key label n=0
    echo -e "  ${BOLD}What would you like to do?${NC}"
    for entry in "${MENU[@]}"; do
        IFS='|' read -r key label _ <<< "$entry"
        if [ "$key" = "#" ]; then
            echo
            echo -e "  ${DIM}${label}${NC}"
            continue
        fi
        [ "$key" = "quit" ] && continue
        n=$((n + 1))
        keys+=("$key")
        names+=("$label")
        if [[ "$label" == *"$DESTRUCTIVE_TAG"* ]]; then
            printf "   ${CYAN}%2d${NC}) ${RED}! %s${NC}\n" "$n" "$label"
        else
            printf "   ${CYAN}%2d${NC}) %s\n" "$n" "$label"
        fi
    done
    echo
    echo -e "    ${CYAN}h${NC}) Help    ${CYAN}q${NC}) Quit"
    echo
    local choice
    while true; do
        read_line "  Choose [1-$n, h, q]: " choice
        case "$choice" in
            q|Q) ACTION_KEY="quit"; ACTION_LABEL="Quit"; return 0 ;;
            h|H|"?") ACTION_KEY="help"; ACTION_LABEL="Help"; return 0 ;;
        esac
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$n" ]; then
            ACTION_KEY="${keys[$((choice - 1))]}"
            ACTION_LABEL="${names[$((choice - 1))]}"
            return 0
        fi
        echo -e "  ${YELLOW}!${NC} \"$choice\" is not an option. Enter a number from 1 to $n, h or q."
    done
}

main_menu() {
    local rc
    while true; do
        clear_screen
        refresh_states --no-sudo
        print_header

        if [ "$HAS_GUM" = true ]; then
            choose_action_gum || quit
        else
            choose_action_plain
        fi
        [ "$ACTION_KEY" = "quit" ] && quit

        clear_screen
        echo
        echo -e "  ${BLUE}▸${NC} ${BOLD}${ACTION_LABEL}${NC}"
        echo
        # Submenus need real states; this may ask for sudo under rootful Docker.
        if [ "$STATES_KNOWN" = false ]; then refresh_states; fi
        # Called in a condition so an unexpected error returns to the menu.
        rc=0
        WENT_BACK=false
        handle_action "$ACTION_KEY" || rc=$?
        [ "$rc" -ne 0 ] && ui_error "Something went wrong (exit code $rc). See the output above."
        # Going back from a submenu returns straight to the main menu.
        [ "$WENT_BACK" = true ] || ui_pause
    done
}

# ──────────────────────────────────────────────────────────────
# Entry point
# ──────────────────────────────────────────────────────────────

if [ "${1:-}" = "--setup" ]; then
    exec "$SCRIPT_DIR/setup-servers.sh"
fi

if [ ! -t 0 ]; then
    echo "homelab.sh is interactive; run it in a terminal (see --help)." >&2
    exit 1
fi

# First run: no server layout yet (the file may hold only RUNTIME= from
# setup-docker.sh).
if ! get_config_value DEPLOYMENT_MODE >/dev/null 2>&1; then
    echo -e "${YELLOW}First run: no server configuration found. Starting the setup wizard...${NC}"
    echo
    "$SCRIPT_DIR/setup-servers.sh"
    if [ ! -f "$HOMELAB_ENV_FILE" ] && ui_confirm "Create your settings file (.env) now and set passwords?" "Yes"; then
        edit_env || true
        ui_pause
    fi
fi

# Show the full check only when something blocks installs.
if ! prereq_out=$(check_prerequisites 2>&1); then
    echo
    echo -e "  ${BOLD}Some requirements are missing:${NC}"
    echo
    echo "$prereq_out"
    echo
    if ! ui_confirm "Open the menu anyway?"; then
        exit 1
    fi
fi

main_menu
