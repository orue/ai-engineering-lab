#!/usr/bin/env bash
# switch-runtime.sh — Make the other installed runtime (Podman ↔ Docker) the
# active one and move the installed stacks to it.
#
# Usage: ./scripts/switch-runtime.sh [options]
#   (no option)          Switch to the other runtime (both must be installed)
#   --fresh              Start the stacks on the new runtime with empty data
#                        instead of copying their volumes over
#   --yes                No questions or typed confirmation (copies data
#                        unless --fresh)
#   --dry-run            Run the checks and show what would happen; change
#                        nothing
#   --rollback           Roll back a switch that was interrupted
#   --activate RUNTIME   Make RUNTIME active without moving stacks — only when
#                        the active runtime isn't installed or runs no stacks
#                        (e.g. right after it was removed)
#
# A switch: stop the stacks on the old runtime (containers and volumes are
# kept, never deleted) → record the new runtime → install the same stacks on
# it → copy each volume's data across (unless --fresh) → check every service
# is up. If any step fails, or you press Ctrl+C, it rolls back: the new
# runtime's stacks are stopped (their volumes kept), the old runtime is
# recorded as active again and its stacks are started. Volumes the new
# runtime already had (from an earlier switch) are backed up before they're
# overwritten. Only one runtime runs at a time: the new one is enabled at
# boot, and once the stacks are up the old one is stopped and disabled at
# boot (never uninstalled). A reboot afterwards clears the old runtime's
# firewall rules. Every step is logged to ~/.local/state/ai-engineering-lab/logs/.
# See docs/CONTAINER-RUNTIME.md.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"
export PROJECT_DIR QUADLET_DIR

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

mode="switch"         # switch | rollback | activate
fresh=false
assume_yes=false
dry_run=false
activate_rt=""
while [ $# -gt 0 ]; do
    case "$1" in
        --fresh) fresh=true ;;
        --yes|-y) assume_yes=true ;;
        --rollback) mode="rollback" ;;
        --activate) mode="activate"; activate_rt="${2:-}"; shift ;;
        --activate=*) mode="activate"; activate_rt="${1#*=}" ;;
        --dry-run|-n) dry_run=true ;;
        -h|--help) sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ui_error "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

if [ "$dry_run" = true ] && [ "$mode" != switch ]; then
    ui_error "--dry-run only works with a switch."
    exit 1
fi

# Both runtimes are up while the stacks move; the install scripts' preflight
# (runtime_preflight) must not stop on that.
export AI_ENGINEERING_LAB_IN_SWITCH=1

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ai-engineering-lab"
LOG_DIR="$STATE_DIR/logs"
TS="$(date +%Y%m%d-%H%M%S)"
LOG=""
log() { [ -n "$LOG" ] && echo "[$(date '+%F %T')] $*" >> "$LOG"; return 0; }
open_log() {  # open_log <name>
    mkdir -p "$LOG_DIR"
    LOG="$LOG_DIR/$1-$TS.log"
    log "switch-runtime.sh $mode (user ${USER:-$(id -un)}, host $(hostname))"
}

# Run a step with its output shown and logged. Usage: step <description> <cmd> [args...]
# Runs in a pipeline, so it must not be used for commands that change this
# shell's state (set_active_runtime, act_as_runtime).
step() {
    local desc="$1"; shift
    echo -e "  ${CYAN}→${NC} ${desc}"
    log "STEP: ${desc} :: $*"
    if "$@" 2>&1 | tee -a "$LOG" | sed -u 's/^/      /'; then
        log "OK: ${desc}"
    else
        log "FAILED: ${desc}"
        return 1
    fi
}

stack_list_names() {  # stack_list_names <stack>... → "A, B"
    local s out=""
    for s in "$@"; do out+="${STACK_NAMES[$s]}, "; done
    echo "${out%, }"
}

# Stacks installed on the runtime acted as.
installed_stacks() {
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        is_stack_installed "$stack" && echo "$stack"
    done
    return 0
}

# Volumes (of the given stacks) that already exist on the runtime acted as.
existing_volumes() {
    local stack vol
    local -a vols
    for stack in "$@"; do
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        for vol in "${vols[@]}"; do
            engine volume inspect "$vol" &>/dev/null && echo "$vol"
        done
    done
    return 0
}

# Prime sudo once if rootful Docker needs it (volume copies run in a pipe,
# where a password prompt would get lost).
prime_sudo_for_docker() {
    if [ "$(runtime_status_of docker)" = needs-sudo ]; then
        sudo -v || { ui_error "Docker needs sudo until your docker group membership applies."; exit 1; }
    fi
}

# Archive a volume of runtime <rt> to a file (helper container on that runtime).
backup_volume() {  # backup_volume <rt> <vol> <file>
    ( act_as_runtime "$1"; engine run --rm -v "$2:/data:ro" "$HELPER_IMAGE" tar czf - -C /data . ) > "$3"
}

# Empty a volume on the runtime acted as.
wipe_volume() {
    engine run --rm -v "$1:/data" "$HELPER_IMAGE" find /data -mindepth 1 -delete
}

# Stream one volume's contents from runtime <from> into the same-named
# volume on <to>, replacing what's there. Helper containers on both ends keep
# in-container ownership (as migrate.sh does between servers).
copy_volume() {  # copy_volume <from> <to> <vol>
    local from="$1" to="$2" vol="$3"
    ( act_as_runtime "$from"; engine run --rm -v "$vol:/data:ro" "$HELPER_IMAGE" tar czf - -C /data . ) \
        | ( act_as_runtime "$to"
            engine volume inspect "$vol" &>/dev/null || engine volume create "$vol" >/dev/null
            engine run --rm -i -v "$vol:/data" "$HELPER_IMAGE" sh -c 'find /data -mindepth 1 -delete && tar xzf - -C /data' )
}

# Stop a stack's services on the runtime acted as (containers may go — under
# Podman they're recreated on start — volumes stay).
stop_stack() {
    local svc
    local -a svcs
    if is_docker; then
        compose_cmd "$1" stop
    else
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$1]}"
        for svc in "${svcs[@]}"; do systemctl --user stop "$svc"; done
    fi
}

container_health_status() {  # running container → healthy|starting|unhealthy|none
    engine inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$1" 2>/dev/null || echo "none"
}

# Wait until every service of the stacks runs (and passes its health check,
# where it has one). Usage: wait_stacks_up <timeout-seconds> <stack>...
wait_stacks_up() {
    local timeout="$1"; shift
    local deadline=$(( SECONDS + timeout )) stack svc st h pending
    local -a svcs
    while :; do
        pending=""
        for stack in "$@"; do
            IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
            for svc in "${svcs[@]}"; do
                st=$(service_state "$svc")
                if [ "$st" != running ]; then pending+="$svc ($st) "; continue; fi
                h=$(container_health_status "$(svc_container "$svc")")
                case "$h" in
                    healthy|none|"") ;;
                    *) pending+="$svc ($h) " ;;
                esac
            done
        done
        [ -z "$pending" ] && { log "All services up: $*"; return 0; }
        if [ "$SECONDS" -ge "$deadline" ]; then
            # Still starting after the wait isn't a failure; stopped or unhealthy is.
            if ! grep -qE '\((stopped|not-installed|unhealthy)\)' <<< "$pending"; then
                ui_warning "Still starting: ${pending% } — check with ./scripts/health.sh"
                log "Still starting at timeout (accepted): $pending"
                return 0
            fi
            ui_error "Not up after ${timeout}s: ${pending% }"
            log "Not up: $pending"
            return 1
        fi
        sleep 5
    done
}

# Free host ports the stacks need. Usage: check_ports_free <stack>...
check_ports_free() {
    local stack svc p busy=""
    local -a svcs
    command -v ss &>/dev/null || { log "ss not found; port check skipped"; return 0; }
    for stack in "$@"; do
        IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
        for svc in "${svcs[@]}"; do
            p=$(service_port "$svc")
            [ -n "$p" ] || continue
            [ -n "$(ss -Hltn "sport = :$p" 2>/dev/null)" ] && busy+="$p "
        done
    done
    if [ -n "$busy" ]; then
        ui_error "Ports still in use after stopping the old stacks: ${busy% }"
        echo "    Something else listens on them (check: sudo ss -ltnp)."
        log "Ports busy: $busy"
        return 1
    fi
    log "Ports free"
}

# ──────────────────────────────────────────────────────────────
# Rollback: back to <from> with its stacks running
# ──────────────────────────────────────────────────────────────

ROLLING_BACK=false
rollback() {  # rollback <from> <to> <stack>...
    local from="$1" to="$2"; shift 2
    local -a stacks=("$@")
    local stack failed=0
    ROLLING_BACK=true
    trap - ERR INT TERM
    set +e
    echo
    ui_section "Rolling back to $(runtime_name "$from")"
    log "ROLLBACK to $from (stacks: ${stacks[*]:-none})"

    if runtime_installed "$to"; then
        act_as_runtime "$to"
        for stack in "${stacks[@]}"; do
            step "Stop ${STACK_NAMES[$stack]} on $(runtime_name "$to") (volumes kept)" park_stack "$stack" \
                || failed=$((failed + 1))
        done
    fi
    if ! runtime_running "$from"; then
        step "Start $(runtime_name "$from") and enable it at boot" wake_runtime "$from" --enable \
            || failed=$((failed + 1))
    fi

    set_active_runtime "$from"
    log "Recorded RUNTIME=$from"
    echo -e "  ${CYAN}→${NC} $(runtime_name "$from") is the active runtime again"
    for stack in "${stacks[@]}"; do
        step "Start ${STACK_NAMES[$stack]} on $(runtime_name "$from")" unpark_stack "$stack" \
            || failed=$((failed + 1))
    done
    if [ ${#stacks[@]} -gt 0 ]; then
        echo -e "  ${CYAN}→${NC} Waiting for the services to come up..."
        wait_stacks_up 180 "${stacks[@]}" || failed=$((failed + 1))
    fi
    echo

    if runtime_installed "$to"; then
        step "Stop $(runtime_name "$to") and disable it at boot (nothing is removed)" sleep_runtime "$to" \
            || ui_warning "Couldn't stop $(runtime_name "$to"); stop it yourself: $(runtime_stop_hint "$to")"
    fi

    if [ "$failed" -eq 0 ]; then
        unset_state RUNTIME_SWITCH_IN_PROGRESS
        log "Rollback complete"
        ui_success "Rolled back: $(runtime_name "$from") is active and its stacks are running."
        echo "    Nothing was deleted on either runtime."
    else
        log "Rollback finished with $failed problem(s)"
        ui_error "Rolled back to $(runtime_name "$from"), but ${failed} step(s) had problems (see above)."
        echo "    Fix them, then run: ./scripts/switch-runtime.sh --rollback"
    fi
    [ -n "$LOG" ] && echo -e "  ${DIM}Log: $LOG${NC}"
    [ "$failed" -eq 0 ]
}

# ──────────────────────────────────────────────────────────────
# --rollback: finish an interrupted switch
# ──────────────────────────────────────────────────────────────

if [ "$mode" = "rollback" ]; then
    ui_header "Roll back runtime switch"
    marker=$(get_state RUNTIME_SWITCH_IN_PROGRESS 2>/dev/null || true)
    if [ -z "$marker" ]; then
        ui_success "No runtime switch is in progress — nothing to roll back."
        exit 0
    fi
    read -r m_from m_to m_stacks <<< "$marker"
    read -ra m_list <<< "${m_stacks:-}"
    open_log "switch-rollback"
    echo -e "  Interrupted switch: $(runtime_name "$m_from") → $(runtime_name "$m_to")${m_stacks:+ (stacks: $(stack_list_names "${m_list[@]}"))}"
    if [ "$assume_yes" != true ] && ! ui_confirm "Roll back to $(runtime_name "$m_from")?" "Yes"; then
        echo "  Cancelled."
        exit 0
    fi
    prime_sudo_for_docker
    rollback "$m_from" "$m_to" "${m_list[@]}"
    exit
fi

if switch_pending; then
    ui_error "A runtime switch didn't finish: $(get_state RUNTIME_SWITCH_IN_PROGRESS)."
    echo "    Roll it back first: ./scripts/switch-runtime.sh --rollback (or the menu's Container runtime section)."
    exit 1
fi

# ──────────────────────────────────────────────────────────────
# --activate: make an installed runtime active, nothing to move
# ──────────────────────────────────────────────────────────────

if [ "$mode" = "activate" ]; then
    case "$activate_rt" in podman|docker) ;; *) ui_error "--activate needs podman or docker"; exit 1 ;; esac
    ui_header "Make $(runtime_name "$activate_rt") the active runtime"
    if [ "$AI_ENGINEERING_LAB_RUNTIME" = "$activate_rt" ]; then
        ui_success "$(runtime_name "$activate_rt") is already the active runtime."
        exit 0
    fi
    if ! runtime_installed "$activate_rt"; then
        ui_error "$(runtime_name "$activate_rt") isn't installed. Install it first: ./scripts/setup-${activate_rt}.sh"
        exit 1
    fi
    if runtime_chosen && [ "$(runtime_status)" = ok ]; then
        mapfile -t active_stacks < <(installed_stacks)
        if [ ${#active_stacks[@]} -gt 0 ]; then
            ui_error "$(runtime_label) still runs stacks: $(stack_list_names "${active_stacks[@]}")."
            echo "    Use a full switch, which moves them: ./scripts/switch-runtime.sh"
            exit 1
        fi
    fi
    open_log "switch-activate"
    prev="${AI_ENGINEERING_LAB_RUNTIME:-none}"
    if ! runtime_running "$activate_rt" || [ -n "$(get_state "RUNTIME_DISABLED_${activate_rt}" 2>/dev/null || true)" ]; then
        step "Start $(runtime_name "$activate_rt") and enable it at boot" wake_runtime "$activate_rt" --enable \
            || { ui_error "Couldn't start $(runtime_name "$activate_rt")."; exit 1; }
    fi
    set_active_runtime "$activate_rt"
    log "Recorded RUNTIME=$activate_rt (was $prev)"
    ui_success "$(runtime_label) is now the active runtime."
    if [ "$prev" != none ] && runtime_installed "$prev"; then
        step "Stop $(runtime_name "$prev") and disable it at boot (nothing is removed)" sleep_runtime "$prev" \
            || ui_warning "Couldn't stop $(runtime_name "$prev"); stop it yourself: $(runtime_stop_hint "$prev")"
    fi

    # Stacks kept stopped here by an earlier switch: offer to bring them back.
    kept=()
    if [ "$(runtime_status)" = ok ]; then
        for stack in "${STACK_ORDER[@]}"; do
            stack_parked "$stack" && kept+=("$stack")
        done
    fi
    if [ ${#kept[@]} -gt 0 ]; then
        echo
        echo "  Stacks kept stopped on $(runtime_name "$activate_rt") from an earlier switch: $(stack_list_names "${kept[@]}")."
        echo -e "  ${DIM}Their data is as it was when they were stopped.${NC}"
        if [ "$assume_yes" != true ] && ui_confirm "Start them now?" "Yes"; then
            for stack in "${kept[@]}"; do
                step "Start ${STACK_NAMES[$stack]}" unpark_stack "$stack" || ui_warning "${STACK_NAMES[$stack]} didn't start; see the log."
            done
        else
            echo "  Left stopped. Install them again from the menu when you want them (their volumes are reused)."
        fi
    fi
    echo -e "  ${DIM}Log: $LOG${NC}"
    exit 0
fi

# ──────────────────────────────────────────────────────────────
# Switch: checks first, nothing changes until confirmed
# ──────────────────────────────────────────────────────────────

ui_header "Switch active runtime"

if ! runtime_chosen; then
    ui_error "No runtime is set up yet. Set one up first: ./ai-engineering-lab.sh → Container runtime → Set up runtime."
    exit 1
fi
FROM="$AI_ENGINEERING_LAB_RUNTIME"
TO="$(other_runtime)"
FROM_NAME="$(runtime_name "$FROM")"
TO_NAME="$(runtime_name "$TO")"

if ! runtime_installed "$TO"; then
    ui_error "${TO_NAME} isn't installed. Install it first: ./ai-engineering-lab.sh → Container runtime → Install ${TO_NAME}."
    exit 1
fi
if ! runtime_installed "$FROM"; then
    ui_error "${FROM_NAME} (the active runtime) isn't installed, so there are no stacks to move."
    echo "    Make ${TO_NAME} active instead: ./scripts/switch-runtime.sh --activate ${TO}"
    exit 1
fi

# The inactive runtime is normally stopped and disabled at boot. Start it
# (without enabling it) so it can be checked; if the switch doesn't go ahead,
# it's stopped again. A dry run doesn't start it, and skips its checks.
TO_CHECKED=true
TO_STARTED_FOR_CHECK=false
SWITCH_COMMITTED=false
revert_check_start() {
    if [ "$TO_STARTED_FOR_CHECK" = true ] && [ "$SWITCH_COMMITTED" != true ]; then
        stop_woken_units
    fi
}
if ! runtime_running "$TO"; then
    if [ "$dry_run" = true ]; then
        TO_CHECKED=false
    else
        echo -e "  ${DIM}${TO_NAME} is stopped (it isn't the active runtime). Starting it to check it; it's stopped again if you don't switch.${NC}"
        if ! wake_runtime "$TO"; then
            ui_error "Couldn't start ${TO_NAME}. Start it yourself ($(runtime_wake_hint "$TO")) and try again."
            exit 1
        fi
        TO_STARTED_FOR_CHECK=true
        trap revert_check_start EXIT
        echo
    fi
fi

# Both runtimes must be reachable: the old one to stop its stacks, the new one to start them.
problem=""
st=$(runtime_status_of "$FROM")
[ "$st" = ok ] || [ "$st" = needs-sudo ] || problem+="${FROM_NAME}: ${st}. "
if [ "$TO_CHECKED" = true ]; then
    st=$(runtime_status_of "$TO")
    [ "$st" = ok ] || [ "$st" = needs-sudo ] || problem+="${TO_NAME}: ${st}. "
fi
if [ -n "$problem" ]; then
    ui_error "A runtime isn't reachable — ${problem% }"
    echo "    Fix it first (Container runtime → Check / repair runtime), then switch."
    exit 1
fi
prime_sudo_for_docker

# The new runtime must be fully set up (compose plugin, daemon, lingering).
if [ "$TO_CHECKED" = true ] && ! ( act_as_runtime "$TO"; check_install_prereqs "" ) >/dev/null 2>&1; then
    ui_error "${TO_NAME} isn't fully set up:"
    ( act_as_runtime "$TO"; check_install_prereqs "" ) 2>&1 | sed 's/^/  /' || true
    echo "    Run ./scripts/setup-${TO}.sh to finish setting it up."
    exit 1
fi

act_as_runtime "$FROM"
mapfile -t STACKS < <(installed_stacks)

# Stacks that only work on the current runtime block the switch.
blocked=()
for stack in "${STACKS[@]}"; do
    stack_supports "$stack" "$TO" || blocked+=("$stack")
done
if [ ${#blocked[@]} -gt 0 ]; then
    ui_error "These stacks only work on ${FROM_NAME}: $(stack_list_names "${blocked[@]}")."
    echo "    Remove them first (Remove a stack), then switch."
    exit 1
fi

if [ ${#STACKS[@]} -gt 0 ] && [ ! -f "$AI_ENGINEERING_LAB_ENV_FILE" ]; then
    ui_error "$AI_ENGINEERING_LAB_ENV_FILE is missing; the stacks can't be installed on ${TO_NAME} without it."
    exit 1
fi

# Everything running / stored on the old runtime, and what of it isn't the lab's.
mapfile -t FROM_RUNNING < <(engine ps --format '{{.Names}}' 2>/dev/null || true)
mapfile -t FROM_VOLS < <(engine volume ls -q 2>/dev/null || true)
declare -A LAB_CONTAINERS=() LAB_VOLUMES=()
for stack in "${STACK_ORDER[@]}"; do
    IFS=',' read -ra _svcs <<< "${STACK_SERVICES[$stack]}"
    for _s in "${_svcs[@]}"; do LAB_CONTAINERS[$(svc_container "$_s")]=1; done
    IFS=',' read -ra _vols <<< "${STACK_VOLUMES[$stack]}"
    for _v in "${_vols[@]}"; do LAB_VOLUMES[$_v]=1; done
done
OTHER_RUNNING=() OTHER_VOLS=()
for _c in "${FROM_RUNNING[@]}"; do [ -n "$_c" ] && [ -z "${LAB_CONTAINERS[$_c]:-}" ] && OTHER_RUNNING+=("$_c"); done
for _v in "${FROM_VOLS[@]}"; do [ -n "$_v" ] && [ -z "${LAB_VOLUMES[$_v]:-}" ] && OTHER_VOLS+=("$_v"); done

TARGET_VOLS=()
kept_on_target=()
if [ "$TO_CHECKED" = true ]; then
    act_as_runtime "$TO"
    mapfile -t TARGET_VOLS < <(existing_volumes "${STACKS[@]}")
    for stack in "${STACK_ORDER[@]}"; do
        [[ " ${STACKS[*]} " == *" $stack "* ]] && continue
        stack_parked "$stack" && kept_on_target+=("$stack")
    done
    act_as_runtime "$FROM"
fi

# --- Summary ---
echo -e "  Active runtime: ${BOLD}$(runtime_label_of "$FROM")${NC}"
echo -e "  Switch to:      ${BOLD}$(runtime_label_of "$TO")${NC}"
echo
if [ ${#STACKS[@]} -eq 0 ]; then
    echo "  No stacks are installed on ${FROM_NAME} — only the active runtime changes."
else
    echo "  Installed on ${FROM_NAME}:"
    for stack in "${STACKS[@]}"; do echo "    • ${STACK_NAMES[$stack]}"; done
    echo
    echo "  What happens to them:"
    echo "    1. They're stopped on ${FROM_NAME}. Their containers and volumes are kept"
    echo "       (nothing is deleted), and they won't start again at boot."
    echo "    2. ${TO_NAME} becomes the active runtime and the same stacks are installed on it."
    echo "    3. Each volume's data is copied from ${FROM_NAME} to ${TO_NAME} (or, if you choose,"
    echo "       they start with empty data)."
    echo "    4. Every service is checked. If anything fails, it rolls back to ${FROM_NAME}."
    echo "    5. ${FROM_NAME} is stopped and disabled at boot (not uninstalled); ${TO_NAME}"
    echo "       is enabled at boot."
    if [ ${#TARGET_VOLS[@]} -gt 0 ]; then
        echo
        echo -e "  ${YELLOW}${TO_NAME} already has these volumes (from an earlier switch):${NC} ${TARGET_VOLS[*]}"
        echo "    They're backed up to $STATE_DIR/switch/$TS/ before they're overwritten."
    fi
fi
if [ ${#kept_on_target[@]} -gt 0 ]; then
    echo
    echo -e "  ${DIM}Kept stopped on ${TO_NAME} from an earlier switch (stays that way): $(stack_list_names "${kept_on_target[@]}")${NC}"
fi
echo
echo "  On ${FROM_NAME} now: ${#FROM_RUNNING[@]} running container(s), ${#FROM_VOLS[@]} volume(s)."
echo -e "  ${YELLOW}Data doesn't carry over between runtimes on its own.${NC} Each runtime keeps its"
echo "  own volumes, images and networks. Only the lab stacks' volumes are copied (unless"
echo "  you start fresh); everything else stays on ${FROM_NAME} and isn't available on ${TO_NAME}."
if [ ${#OTHER_RUNNING[@]} -gt 0 ]; then
    echo -e "  ${YELLOW}Not from this project, running — stopped with ${FROM_NAME} (not deleted):${NC} ${OTHER_RUNNING[*]}"
fi
if [ ${#OTHER_VOLS[@]} -gt 0 ]; then
    echo -e "  ${YELLOW}Not from this project, volumes — stay on ${FROM_NAME} only:${NC} ${OTHER_VOLS[*]}"
fi
echo -e "  ${DIM}Moving data by hand: docs/CONTAINER-RUNTIME.md#migrating-data-by-hand${NC}"
echo

if [ "$dry_run" = true ]; then
    if [ "$TO_CHECKED" != true ]; then
        ui_warning "${TO_NAME} is stopped, so it wasn't checked (a real switch starts it first)."
    fi
    ui_success "Dry run — nothing was changed. Run without --dry-run to switch."
    exit 0
fi

if [ ${#STACKS[@]} -gt 0 ] && [ "$assume_yes" != true ] && [ "$fresh" != true ]; then
    COPY_OPT="Copy their data to ${TO_NAME} (recommended)"
    FRESH_OPT="Start them on ${TO_NAME} with empty data (the ${FROM_NAME} copy is kept)"
    choice=$(ui_choose "What should the stacks on ${TO_NAME} start with?" "$COPY_OPT" "$FRESH_OPT") \
        || { echo "  Cancelled — nothing was changed."; exit 0; }
    [ "$choice" = "$FRESH_OPT" ] && fresh=true
fi

if [ "$assume_yes" != true ]; then
    ui_confirm "Switch from ${FROM_NAME} to ${TO_NAME}?" || { echo "  Cancelled — nothing was changed."; exit 0; }
    echo -e "  ${YELLOW}Type ${BOLD}SWITCH${NC}${YELLOW} to confirm:${NC}"
    typed=""
    if [ "$HAS_GUM" = true ]; then
        typed=$(gum input --placeholder "SWITCH" --width 20) || typed=""
    else
        read -rp "  > " typed || typed=""
    fi
    if [ "$typed" != "SWITCH" ]; then
        echo "  Cancelled — nothing was changed."
        exit 0
    fi
    echo
fi

# ──────────────────────────────────────────────────────────────
# Switch: from here on, a failure rolls back
# ──────────────────────────────────────────────────────────────

open_log "switch-${FROM}-to-${TO}"
log "Stacks: ${STACKS[*]:-none}; data: $([ "$fresh" = true ] && echo fresh || echo copy); existing target volumes: ${TARGET_VOLS[*]:-none}"
log "On ${FROM} before the switch: running: ${FROM_RUNNING[*]:-none}; volumes: ${FROM_VOLS[*]:-none}"
# Starting / stopping system units needs sudo; ask now, not in a piped step.
if { [ "$(recorded_docker_mode)" = rootful ] || _unit_enabled system podman.socket; } && ! sudo -n true 2>/dev/null; then
    sudo -v || { ui_error "sudo is needed to start and stop the runtimes' system services."; exit 1; }
fi
SWITCH_COMMITTED=true
trap - EXIT
set_state RUNTIME_SWITCH_IN_PROGRESS "$FROM $TO ${STACKS[*]}"

MAIN_PID=$BASHPID
on_failure() {
    # Subshells inherit the trap (set -E); only the main shell rolls back.
    [ "$BASHPID" = "$MAIN_PID" ] || exit 1
    [ "$ROLLING_BACK" = true ] && exit 1
    echo
    ui_error "The switch failed — rolling back."
    log "Switch failed; rolling back"
    rollback "$FROM" "$TO" "${STACKS[@]}"
    exit 1
}
trap on_failure ERR
trap 'echo; log "Interrupted"; on_failure' INT TERM

ui_section "Switching ${FROM_NAME} → ${TO_NAME}"

# 0. The new runtime runs from now on, at boot too.
step "Start ${TO_NAME} and enable it at boot" wake_runtime "$TO" --enable

# 1. Back up volumes the new runtime already has before anything overwrites them.
if [ ${#TARGET_VOLS[@]} -gt 0 ]; then
    SNAP_DIR="$STATE_DIR/switch/$TS"
    mkdir -p "$SNAP_DIR"
    chmod 700 "$SNAP_DIR"
    for vol in "${TARGET_VOLS[@]}"; do
        step "Back up ${TO_NAME} volume $vol → $SNAP_DIR/${TO}-${vol}.tar.gz" \
            backup_volume "$TO" "$vol" "$SNAP_DIR/${TO}-${vol}.tar.gz"
    done
fi

# 2. Stop the stacks on the old runtime (kept, not removed).
act_as_runtime "$FROM"
for stack in "${STACKS[@]}"; do
    step "Stop ${STACK_NAMES[$stack]} on ${FROM_NAME} (containers and volumes kept)" park_stack "$stack"
done
if [ ${#STACKS[@]} -gt 0 ]; then
    step "Check the stacks' ports are free" check_ports_free "${STACKS[@]}"
fi

# 3. Make the new runtime active.
set_active_runtime "$TO"
log "Recorded RUNTIME=$TO"
echo -e "  ${CYAN}→${NC} ${TO_NAME} is now the active runtime (RUNTIME=${TO})"

if [ "$fresh" = true ] && [ ${#TARGET_VOLS[@]} -gt 0 ]; then
    for vol in "${TARGET_VOLS[@]}"; do
        step "Empty ${TO_NAME} volume $vol (backed up above)" wipe_volume "$vol"
    done
fi

# 4. Install the stacks on the new runtime (the install scripts read RUNTIME=).
for stack in "${STACKS[@]}"; do
    step "Install ${STACK_NAMES[$stack]} on ${TO_NAME}" "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}"
    is_docker || drop_parked_stack "$stack"
done

# 5. Copy the data across: stop the new stack, copy each volume, start it again.
if [ "$fresh" != true ]; then
    for stack in "${STACKS[@]}"; do
        IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
        step "Stop ${STACK_NAMES[$stack]} on ${TO_NAME} for the data copy" stop_stack "$stack"
        for vol in "${vols[@]}"; do
            if ( act_as_runtime "$FROM"; engine volume inspect "$vol" &>/dev/null ); then
                step "Copy volume $vol: ${FROM_NAME} → ${TO_NAME}" copy_volume "$FROM" "$TO" "$vol"
            else
                log "Volume $vol not on $FROM; skipped"
                echo -e "  ${DIM}  (volume $vol isn't on ${FROM_NAME}; skipped)${NC}"
            fi
        done
        step "Start ${STACK_NAMES[$stack]} on ${TO_NAME}" start_stack "$stack"
    done
fi

# 6. Check every service is up.
if [ ${#STACKS[@]} -gt 0 ]; then
    echo -e "  ${CYAN}→${NC} Waiting for the services to come up..."
    wait_stacks_up 180 "${STACKS[@]}" || on_failure
fi

trap - ERR INT TERM
unset_state RUNTIME_SWITCH_IN_PROGRESS
log "Switch complete"

# 7. Only one runtime runs: stop the old one and keep it from starting at
# boot. Nothing is removed. Its stacks are already stopped; anything else it
# still runs is stopped too (Docker: with its daemon; Podman has none).
act_as_runtime "$FROM"
old_stopped=true
if ! is_docker && [ -n "$(engine ps -q 2>/dev/null)" ]; then
    step "Stop the other containers still running on ${FROM_NAME} (not removed)" engine stop --all || old_stopped=false
fi
step "Stop ${FROM_NAME} and disable it at boot (not uninstalled)" sleep_runtime "$FROM" || old_stopped=false
act_as_runtime "$TO"
echo
ui_success "${TO_NAME} is now the active runtime${STACKS[*]:+ and runs $(stack_list_names "${STACKS[@]}")}."
if [ ${#STACKS[@]} -gt 0 ]; then
    echo "    On ${FROM_NAME}, the stacks are stopped; their containers and volumes are kept."
    echo "    To free the space, remove ${FROM_NAME}: ./ai-engineering-lab.sh → Container runtime → Remove runtime."
fi
[ -n "${SNAP_DIR:-}" ] && echo "    Backups of ${TO_NAME}'s earlier volumes: $SNAP_DIR"
if [ "$old_stopped" != true ]; then
    ui_warning "${FROM_NAME} couldn't be fully stopped. Stop it yourself: $(runtime_stop_hint "$FROM")"
fi
if [ "$FROM" = podman ] && [ -n "$(quadlet_counts)" ]; then
    ui_warning "Podman quadlets that aren't this project's still start containers at boot: $(quadlet_counts | awk '{print $2}' | paste -sd' ' -)"
    echo "    Move them out of that folder if Podman should stay off."
fi
echo
echo -e "  ${BOLD}Reboot recommended:${NC} ${FROM_NAME}'s firewall rules and network interfaces"
echo "  stay until the next boot. This script doesn't touch iptables or nftables."
[ "$FROM" = docker ] && echo "  (Docker sets the FORWARD policy to DROP, which can cut Podman containers off.)"
echo "  Check afterwards: ./scripts/runtime-status.sh"
echo -e "  ${DIM}Log: $LOG${NC}"
