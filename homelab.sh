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
STATES_KNOWN=true         # false when the runtime can't be queried right now
STATES_REASON=""          # why, when STATES_KNOWN=false
RT_STATUS=""              # runtime_status of the active runtime

all_service_units() {
    local stack svc
    local -a svcs
    for stack in "${STACK_ORDER[@]}"; do
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do echo "$svc"; done
    done
}

# States come from the runtime itself (systemctl for Podman's quadlet
# units, `docker ps` for Docker), never from stored config. When the query
# can't run, states are marked unknown instead of "nothing installed".
# Usage: refresh_states [--no-sudo]
# --no-sudo leaves states unknown rather than prompting for a password.
refresh_states() {
    SVC_STATE=()
    STATES_KNOWN=true
    STATES_REASON=""
    RT_STATUS=$(runtime_status)
    case "$RT_STATUS" in
        not-installed)
            # No runtime, so nothing can be installed.
            return 0 ;;
        needs-sudo)
            if [ "${1:-}" = "--no-sudo" ]; then
                STATES_KNOWN=false
                STATES_REASON="Docker needs sudo until your docker group membership applies"
                return 0
            fi ;;
        daemon-down)
            STATES_KNOWN=false
            STATES_REASON="the Docker daemon isn't running"
            return 0 ;;
        no-user-systemd)
            STATES_KNOWN=false
            STATES_REASON="no systemd user session (log in as ${USER:-$(id -un)} directly, not via su or sudo)"
            return 0 ;;
    esac

    local out
    if is_docker; then
        if ! out=$(engine ps -a --format '{{.Names}}	{{.State}}' 2>/dev/null); then
            STATES_KNOWN=false
            STATES_REASON="\`docker ps\` failed"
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
        done <<< "$out"
    else
        local -a units
        mapfile -t units < <(all_service_units)
        if ! out=$(systemctl --user show -p Id,LoadState,ActiveState "${units[@]}" 2>/dev/null); then
            STATES_KNOWN=false
            STATES_REASON="\`systemctl --user\` failed"
            return 0
        fi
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
        done <<< "$out"$'\n'
    fi
}

# Is any stack installed? (Uses the states from refresh_states.)
any_stack_installed() {
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        stack_installed "$stack" && return 0
    done
    return 1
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
# Every header value is queried live on each redraw (installs, switches and
# upgrades change them); these are cheap reads of /proc, /etc and a few
# --version calls, so redrawing stays fast.
_HOST="" _IP="" _OS="" _KERNEL="" _USER=""
read_host_info() {
    _HOST=$(hostname -s 2>/dev/null || hostname 2>/dev/null || true)
    _HOST="${_HOST:-unknown}"
    _IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
    # shellcheck disable=SC1091
    _OS=$( (. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-}") || true)
    _OS="${_OS:-unknown OS}"
    _KERNEL=$(uname -r 2>/dev/null || echo "unknown")
    _USER="${USER:-$(id -un)}"
}

# Header layout: a 10-character label column, values from column 13, and
# continuation lines indented to the same column — the same in every state.
HDR_INDENT="            "
hdr_line() {  # hdr_line <label> [value]
    printf '  %b%-10s%b' "$BOLD" "$1" "$NC"
    [ -n "${2:-}" ] && echo -ne "$2"
    echo
}
hdr_more() { echo -e "${HDR_INDENT}$1"; }

# "CPU 4 cores (load 0.12) · RAM 1.2/15.5 GiB · disk / 23G/98G (24%)"
resources_line() {
    local cores load mem disk
    cores=$(nproc 2>/dev/null || true)
    load=$(awk '{print $1}' /proc/loadavg 2>/dev/null || true)
    mem=$(free -b 2>/dev/null | awk '/^Mem:/ {printf "%.1f/%.1f GiB", ($2-$7)/1073741824, $2/1073741824}' || true)
    disk=$(df -h / 2>/dev/null | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}' || true)
    local cpu="CPU unknown"
    [ -n "$cores" ] && cpu="CPU ${cores} cores${load:+ (load ${load})}"
    echo -e "${cpu} ${DIM}·${NC} RAM ${mem:-unknown} ${DIM}·${NC} disk / ${disk:-unknown}"
}

# Server mode, from .homelab.conf (written by "Configure servers").
mode_line() {
    case "${DEPLOYMENT_MODE:-}" in
        multi) echo -e "multi-server ${DIM}·${NC} this is ${THIS_SERVER:-unknown}" ;;
        single) echo "single server" ;;
        *) echo -e "single server ${DIM}(servers not configured)${NC}" ;;
    esac
}

# "Homelab Containers 0.1.0 · commit 1a2b3c4-dirty"
project_line() {
    local ver commit
    ver=$(cat "$PROJECT_DIR/VERSION" 2>/dev/null || echo "unknown")
    if [ ! -e "$PROJECT_DIR/.git" ]; then
        commit="not a git checkout"
    elif ! command -v git &>/dev/null; then
        commit="commit unknown (git not installed)"
    else
        commit=$(git -C "$PROJECT_DIR" describe --always --dirty --abbrev=7 --exclude='*' 2>/dev/null \
            || git -C "$PROJECT_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown")
        commit="commit ${commit}"
    fi
    echo -e "Homelab Containers ${ver} ${DIM}·${NC} ${commit}"
}

print_host() {
    local host="$_HOST"
    [ -n "$_IP" ] && host+=" ($_IP)"
    hdr_line "Host" "${host} ${DIM}·${NC} ${_OS} ${DIM}·${NC} kernel ${_KERNEL}"
    hdr_more "$(resources_line)"
    hdr_more "$(mode_line)"
    if [ "${DEPLOYMENT_MODE:-}" = "multi" ]; then
        local i
        for (( i=1; i<=${SERVER_COUNT:-0}; i++ )); do
            local name_var="SERVER_${i}_NAME" ip_var="SERVER_${i}_IP" stacks_var="SERVER_${i}_STACKS"
            local marker="" sk joined=""
            [ "${!name_var:-}" = "${THIS_SERVER:-}" ] && marker="  ${GREEN}← this server${NC}"
            local -a keys=()
            IFS=',' read -ra keys <<< "${!stacks_var:-}"
            for sk in "${keys[@]}"; do joined+="${STACK_NAMES[$sk]:-$sk}, "; done
            hdr_more "  $(printf '%-14s %-16s' "${!name_var:-?}" "${!ip_var:-?}")${DIM}${joined%, }${NC}${marker}"
        done
    fi
    hdr_more "$(project_line)"
}

# Is the active runtime actually installed? (HOMELAB_RUNTIME falls back to
# "podman" when nothing is installed or recorded.)
runtime_in_use() { command -v "$HOMELAB_RUNTIME" &>/dev/null; }

# "Podman 4.9.3 (in use) · Docker 29.1.2 (installed, not used)" — only the
# runtimes that are installed; empty when there are none.
runtimes_line() {
    local rt name ver line="" sep=""
    for rt in podman docker; do
        ver=$(runtime_version "$rt")
        [ -n "$ver" ] || continue
        name="Podman"; [ "$rt" = "docker" ] && name="Docker"
        line+="${sep}${name} ${ver} "
        if [ "$rt" = "$HOMELAB_RUNTIME" ]; then
            local detail="in use"
            [ "$rt" = "docker" ] && detail="${DOCKER_MODE}, in use"
            line+="${GREEN}(${detail})${NC}"
        else
            line+="${DIM}(installed, not used)${NC}"
        fi
        sep=" ${DIM}·${NC} "
    done
    echo "$line"
}

# Checks for what is installed or configured, with a hint for each problem.
# Nothing installed or configured → the label alone.
print_checks() {
    local -a parts=() hints=()
    local ok="${GREEN}✓${NC}" warn="${YELLOW}!${NC}" fail="${RED}✗${NC}"
    local rt="Podman"
    is_docker && rt="Docker"

    case "$RT_STATUS" in
        not-installed) ;;   # nothing to check; "Install a stack" sets one up
        daemon-down)
            parts+=("$fail Docker not running")
            if [ "$DOCKER_MODE" = "rootless" ]; then hints+=("Start it: systemctl --user start docker")
            else hints+=("Start it: sudo systemctl start docker"); fi ;;
        needs-sudo)
            parts+=("$warn Docker needs sudo")
            hints+=("Log out and back in so your docker group membership applies") ;;
        no-user-systemd)
            parts+=("$fail no systemd user session")
            hints+=("Log in as ${_USER} directly (SSH or console), not via su or sudo") ;;
        *)
            local ready="${rt} running"
            is_docker || ready="Podman ready"   # no daemon to run
            if [ "$STATES_KNOWN" = true ]; then parts+=("$ok ${ready}")
            else parts+=("$warn ${rt} not responding"); hints+=("Status unknown: ${STATES_REASON}"); fi ;;
    esac

    if runtime_in_use && { ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; }; then
        if [ -e "/var/lib/systemd/linger/$_USER" ]; then parts+=("$ok lingering")
        else parts+=("$fail lingering off"); hints+=("Services won't start at boot: sudo loginctl enable-linger $_USER"); fi
    fi

    # .env matters once there's a runtime to install stacks with, or once it exists.
    if [ -f "$HOMELAB_ENV_FILE" ]; then
        if grep -q '=changeme_' "$HOMELAB_ENV_FILE" 2>/dev/null; then
            parts+=("$warn default passwords"); hints+=("Replace the changeme_* values: choose \"Edit settings (.env)\"")
        else
            parts+=("$ok .env")
        fi
    elif runtime_in_use; then
        parts+=("$warn no .env"); hints+=("Create your settings file: choose \"Edit settings (.env)\"")
    fi

    [ "$HAS_GUM" = true ] && parts+=("$ok gum")

    local line="" p
    for p in "${parts[@]}"; do line+="${p}   "; done
    hdr_line "Checks" "${line%   }"
    for p in "${hints[@]}"; do hdr_more "${DIM}→ ${p}${NC}"; done
}

# Installed services in three columns. No stacks → the label alone.
print_services() {
    if [ "$RT_STATUS" != "not-installed" ] && [ "$STATES_KNOWN" = false ]; then
        hdr_line "Services" "${YELLOW}unknown${NC} ${DIM}— ${STATES_REASON}${NC}"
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
        hdr_line "Services"
        return
    fi

    local summary="${running} running"
    [ "$stopped" -gt 0 ] && summary+=", ${stopped} stopped"
    [ "$failed" -gt 0 ] && summary+=", ${RED}${failed} failed${NC}${DIM}"
    hdr_line "Services" "${DIM}${summary} · ${stacks} of ${#STACK_ORDER[@]} stacks installed${NC}"
    hdr_more "${DIM}${GREEN}●${NC}${DIM} running  ${YELLOW}○${NC}${DIM} stopped  ${RED}✗${NC}${DIM} failed${NC}"

    local i col
    for (( i=0; i<${#items[@]}; i+=3 )); do
        local row=""
        for col in 0 1 2; do
            local idx=$((i + col))
            [ "$idx" -lt "${#items[@]}" ] || break
            local icon label port text
            IFS='|' read -r icon label port <<< "${items[$idx]}"
            text="$label"
            [ -n "$port" ] && text+=" :$port"
            row+="$(printf '%b %-22s ' "$icon" "$text")"
        done
        hdr_more "$row"
    done
}

# Four labeled sections, always in this order and always present: Host,
# Runtime, Checks, Services.
print_header() {
    read_host_info
    unset DEPLOYMENT_MODE THIS_SERVER SERVER_COUNT
    load_config 2>/dev/null || true

    echo
    print_host
    echo
    hdr_line "Runtime" "$(runtimes_line)"
    echo
    print_checks
    echo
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

# Is a runtime ready for installs? Podman (and rootless Docker) need
# lingering so services start at boot; Docker needs its daemon and the
# compose plugin. Prints what's missing.
runtime_ready() {
    local missing=()
    case "$(runtime_status)" in
        daemon-down) missing+=("the Docker daemon isn't running") ;;
        no-user-systemd) missing+=("there's no systemd user session") ;;
    esac
    if is_docker && ! engine compose version &>/dev/null; then
        missing+=("the docker compose plugin is missing")
    fi
    if ! is_docker || [ "$DOCKER_MODE" = "rootless" ]; then
        [ -e "/var/lib/systemd/linger/${USER:-$(id -un)}" ] || missing+=("lingering is off")
    fi
    [ ${#missing[@]} -eq 0 ] && return 0
    local joined
    printf -v joined '%s, ' "${missing[@]}"
    echo "${joined%, }"
    return 1
}

# Install and configure a runtime with its setup script, then make it this
# lab's runtime. Usage: install_runtime podman|docker [rootful|rootless]
install_runtime() {
    local rt="$1" mode="${2:-}" rc=0
    local -a args=()
    [ -n "$mode" ] && args+=(--mode "$mode")
    trap 'true' INT
    "$SCRIPT_DIR/setup-${rt}.sh" "${args[@]}" || rc=$?
    trap - INT
    echo
    if [ "$rc" -ne 0 ] || ! command -v "$rt" &>/dev/null; then
        ui_error "${rt^} setup didn't finish. Fix the problem above, then try again."
        return 1
    fi
    use_runtime "$rt" ${mode:+"$mode"}
    ui_success "$(runtime_label) is installed and set as this lab's runtime."
}

# Ask which runtime to install. Returns non-zero on back.
choose_runtime_to_install() {
    pick "Which container runtime should this server use?" \
        "Podman — rootless; stacks run as systemd services (recommended)" \
        "Docker (rootful) — Docker's standard system daemon" \
        "Docker (rootless) — a per-user Docker daemon" || return 1
    echo
    case "$PICK" in
        0) install_runtime podman ;;
        1) install_runtime docker rootful ;;
        2) install_runtime docker rootless ;;
    esac
}

# First step of every install: settle which runtime this server uses.
# Once stacks are installed it stays (switching is a separate, guided
# operation); otherwise it's detected, chosen or installed here.
# Returns non-zero if the user backs out or setup fails.
prepare_install_runtime() {
    if runtime_in_use && [ "$STATES_KNOWN" = true ] && any_stack_installed; then
        echo -e "  Runtime: ${BOLD}$(runtime_label)${NC} ${DIM}— stacks are already installed with it${NC}"
        echo -e "  ${DIM}To change runtimes, use Container runtime → Switch runtime.${NC}"
        echo
        return 0
    fi
    if runtime_in_use && [ "$STATES_KNOWN" = false ]; then
        # Can't see what's installed; don't risk splitting the lab.
        ui_warning "Can't tell which stacks are installed (${STATES_REASON}). Using $(runtime_label)."
        echo
        return 0
    fi

    local pv dv rt=""
    pv=$(runtime_version podman)
    dv=$(runtime_version docker)
    if [ -n "$pv" ] && [ -n "$dv" ]; then
        echo "  Both Podman ${pv} and Docker ${dv} are installed."
        local -a opts=("Podman ${pv}" "Docker ${dv}")
        is_docker && opts=("Docker ${dv}" "Podman ${pv}")
        pick "Which one should this server use?" "${opts[@]}" || return 1
        echo
        case "${opts[$PICK]}" in Podman*) rt=podman ;; *) rt=docker ;; esac
    elif [ -n "$pv" ]; then
        rt=podman
        ui_success "Podman ${pv} is installed — using it."
    elif [ -n "$dv" ]; then
        rt=docker
        ui_success "Docker ${dv} is installed — using it."
    else
        echo "  No container runtime is installed yet. Pick one and it will be"
        echo "  installed and set up now (this needs sudo)."
        echo
        choose_runtime_to_install || return 1
        refresh_states
        echo
        return 0
    fi

    use_runtime "$rt"
    refresh_states

    local missing
    if ! missing=$(runtime_ready); then
        ui_warning "$(runtime_label) isn't fully set up: ${missing}."
        if ui_confirm "Run the ${rt^} setup script to finish setting it up?" "Yes"; then
            echo
            local mode=""
            is_docker && mode="$DOCKER_MODE"
            install_runtime "$rt" ${mode:+"$mode"} || return 1
            refresh_states
        else
            echo -e "  ${DIM}Continuing; the install will stop if it can't run.${NC}"
        fi
    fi
    echo
}

install_stack_menu() {
    prepare_install_runtime || return 0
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
    prepare_install_runtime || return 0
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

# For screens that list installed stacks or services: when states can't be
# read, say why instead of claiming nothing is installed.
states_or_explain() {
    [ "$STATES_KNOWN" = true ] && return 0
    ui_warning "Can't read service states: ${STATES_REASON}."
    return 1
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
    states_or_explain || return 0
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
    states_or_explain || return 0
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
    states_or_explain || return 0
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
    states_or_explain || return 0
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

# "Podman 4.9.3" / "Docker (not installed)" for runtime pickers.
rt_choice_label() {
    local rt="$1" extra="${2:-}" ver name="${1^}"
    ver=$(runtime_version "$rt")
    if [ -n "$ver" ]; then echo "${name} ${ver} — installed${extra}"
    else echo "${name} — not installed${extra}"; fi
}

# Container runtime → Install a runtime. An installed runtime is checked,
# not reinstalled.
rt_install_menu() {
    echo -e "  Installed now: $( [ -n "$(runtimes_line)" ] && runtimes_line || echo -e "${DIM}none${NC}")"
    echo
    local pv dv
    pv=$(runtime_version podman); dv=$(runtime_version docker)
    pick "Install which runtime?" \
        "Podman${pv:+ ${pv} (installed)} — rootless; stacks run as systemd services (recommended)" \
        "Docker (rootful)${dv:+ ${dv} (installed)} — Docker's standard system daemon" \
        "Docker (rootless)${dv:+ ${dv} (installed)} — a per-user Docker daemon" || return 0
    echo
    local rt mode=""
    case "$PICK" in
        0) rt=podman ;;
        1) rt=docker; mode=rootful ;;
        2) rt=docker; mode=rootless ;;
    esac

    # Stacks already run on the other runtime: installing this one would
    # make it the lab's runtime underneath them.
    if runtime_in_use && [ "$rt" != "$HOMELAB_RUNTIME" ] && [ "$STATES_KNOWN" = true ] && any_stack_installed; then
        ui_warning "Stacks are installed with $(runtime_label)."
        echo "    To move them to ${rt^}, use \"Switch runtime\" — it backs up, reinstalls and restores them."
        return 0
    fi

    if ! command -v "$rt" &>/dev/null; then
        echo "  Installing ${rt^} from $([ "$rt" = podman ] && echo "Ubuntu's apt repository" || echo "Docker's official apt repository") (needs sudo)..."
        echo
        install_runtime "$rt" ${mode:+"$mode"}
        return
    fi

    ui_success "${rt^} $(runtime_version "$rt") is already installed — not reinstalling it."
    if [ "$rt" = "docker" ] && [ "$(detect_docker_mode)" != "$mode" ]; then
        ui_warning "It's set up as $(detect_docker_mode) Docker. To change modes, uninstall it and install it again."
        mode=$(detect_docker_mode)
    fi
    use_runtime "$rt" ${mode:+"$mode"}
    refresh_states
    local missing
    if missing=$(runtime_ready); then
        ui_success "$(runtime_label) is set up and ready for this lab."
    else
        ui_warning "$(runtime_label) isn't fully set up: ${missing}."
        if ui_confirm "Run the ${rt^} setup script to finish setting it up?" "Yes"; then
            echo
            install_runtime "$rt" ${mode:+"$mode"}
        fi
    fi
}

# Container runtime → Check / repair runtime
rt_check_menu() {
    if ! runtime_in_use; then
        ui_warning "No container runtime is in use. Choose \"Install a runtime\"."
        return 0
    fi
    local rt="${HOMELAB_RUNTIME^}"
    echo -e "  Runtime: ${BOLD}$(runtime_label)${NC}"
    echo
    check_prerequisites || true
    echo
    if ui_confirm "Run the full ${rt} setup script to repair it?"; then
        local mode=""
        is_docker && mode="$DOCKER_MODE"
        install_runtime "$HOMELAB_RUNTIME" ${mode:+"$mode"}
    fi
}

# Container runtime → Uninstall a runtime: preview, uninstall, or verify.
rt_uninstall_menu() {
    pick "Uninstall which runtime?" "$(rt_choice_label podman)" "$(rt_choice_label docker)" || return 0
    local rt=podman
    [ "$PICK" -eq 1 ] && rt=docker
    pick "Uninstall ${rt^}" \
        "Preview — list everything that would be removed (dry run, changes nothing)" \
        "Uninstall ${rt^} completely — packages, data, files, network rules $DESTRUCTIVE_TAG" \
        "Verify — check that no trace of ${rt^} is left" || return 0
    echo
    case "$PICK" in
        0) run_step "$SCRIPT_DIR/uninstall-runtime.sh" --runtime "$rt" --dry-run ;;
        1)
            run_step "$SCRIPT_DIR/uninstall-runtime.sh" --runtime "$rt"
            ui_pause
            # The runtime this menu was using may be gone; start fresh.
            exec "$PROJECT_DIR/homelab.sh"
            ;;
        2) run_step "$SCRIPT_DIR/uninstall-runtime.sh" --runtime "$rt" --verify ;;
    esac
}

rt_switch() {
    run_step "$SCRIPT_DIR/switch-runtime.sh"
    ui_pause
    # The runtime may have changed under this process; start fresh.
    exec "$PROJECT_DIR/homelab.sh"
}

# Preview first by default: the dry run lists exactly what a reset would
# remove (queried live) and changes nothing.
uninstall_menu() {
    pick "Uninstall / Reset" \
        "Preview — list everything that would be removed (dry run, changes nothing)" \
        "Uninstall / Reset — remove it all $DESTRUCTIVE_TAG" || return 0
    echo
    if [ "$PICK" -eq 0 ]; then
        run_step "$SCRIPT_DIR/reset.sh" --dry-run
    else
        confirm_then "This removes everything the lab created on this server. Continue?" "$SCRIPT_DIR/reset.sh"
    fi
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

# Ubuntu package updates (security and bug fixes) within the current
# release. Needs nothing from the lab; held packages (a pinned Docker
# version) stay held.
update_os_packages() {
    if ! command -v apt-get &>/dev/null; then
        ui_error "apt-get not found — this option is for Ubuntu."
        return 1
    fi
    echo "Refreshing the package lists (needs sudo)..."
    sudo apt-get update </dev/null || { ui_error "apt-get update failed — see above."; return 1; }
    echo
    local -a pkgs
    mapfile -t pkgs < <(apt list --upgradable 2>/dev/null | awk -F/ 'NR>1 && NF>1 {print $1}')
    if [ ${#pkgs[@]} -eq 0 ]; then
        ui_success "All packages are up to date."
    else
        echo -e "  ${BOLD}${#pkgs[@]} package(s) can be upgraded:${NC}"
        printf '%s  ' "${pkgs[@]}" | fold -s -w 72 | sed 's/^/    /'
        echo
        echo
        ui_confirm "Upgrade them now?" "Yes" || { echo "  Cancelled."; return 0; }
        echo
        sudo apt-get upgrade -y || { ui_error "apt-get upgrade failed — see above."; return 1; }
        echo
        ui_success "Packages upgraded."
    fi
    if [ -f /var/run/reboot-required ]; then
        ui_warning "A reboot is needed to finish (e.g. a new kernel): sudo reboot"
        is_docker || echo -e "    ${DIM}Stacks with lingering on start again by themselves after the reboot.${NC}"
    fi
}

show_about() {
    read_host_info
    local rt_label="none installed"
    runtime_in_use && rt_label=$(runtime_label)
    ui_section "Homelab Containers $HOMELAB_VERSION"
    echo
    printf "  %-16s %s\n" "Project folder" "$PROJECT_DIR"
    printf "  %-16s %s\n" "Runtime" "$rt_label"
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
    "osupdate|Update Ubuntu packages|Install security and bug-fix updates for the current Ubuntu release (apt upgrade)."
    "#|Container runtime|"
    "rt_install|Install a runtime|Install Podman (Ubuntu apt) or Docker (Docker's apt repo) and set it up for this lab. An installed one is checked, not reinstalled."
    "rt_check|Check / repair runtime|Check the runtime's setup (daemon, lingering, socket) and re-run its setup script."
    "rt_update|Update runtime packages|Update Podman or Docker, or pin a Docker version."
    "rt_switch|Switch runtime (Podman ⇄ Docker) $DESTRUCTIVE_TAG|Back up the stacks, move them to the other runtime and restore their data."
    "rt_uninstall|Uninstall a runtime $DESTRUCTIVE_TAG|Preview, completely remove, or verify removal of Podman or Docker. Blocked while stacks use it."
    "#|Danger zone|"
    "restore|Restore volumes from backup $DESTRUCTIVE_TAG|Replace a stack's current data with a backup archive."
    "reset|Uninstall / Reset $DESTRUCTIVE_TAG|Preview (dry run) or remove everything this project created here — stacks, data, images, configs, optionally firewall rules and settings — to start from scratch. Keeps the runtime, gum and lingering."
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
        rt_install) run_step rt_install_menu ;;
        rt_check) run_step rt_check_menu ;;
        rt_update) run_step "$SCRIPT_DIR/update-runtime.sh" ;;
        rt_switch) rt_switch ;;
        rt_uninstall) rt_uninstall_menu ;;
        osupdate) run_step update_os_packages ;;
        restore) confirm_then "Restoring replaces the current data of the stacks you pick. Continue?" "$SCRIPT_DIR/restore.sh" ;;
        reset) uninstall_menu ;;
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

# Straight into the menu: nothing is installed or checked up front. The
# header shows what's missing, and "Install a stack" sets up the runtime.
main_menu
