#!/usr/bin/env bash
# migrate.sh — Move a stack and its data from one server to another (multi-server mode).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ui_header "AI-LAB — Migrate"

# Stack data is defined in lib-ai-engineering-lab.sh (single source of truth)

# --- Prerequisite checks ---

check_migrate_prerequisites() {
    local ok=true

    echo "Checking prerequisites..."
    echo

    # Multi-server mode, with the shared registry
    load_config 2>/dev/null || true
    if [ "${DEPLOYMENT_MODE:-single}" != "multi" ]; then
        echo -e "  ${RED}✗${NC} Multi-server mode not active"
        echo "    Migration requires multi-server mode. Menu: Set up multi-server mode (or ./scripts/setup-servers.sh)"
        ok=false
    elif [ "$REGISTRY_SOURCE" != file ]; then
        echo -e "  ${RED}✗${NC} No shared server registry${REGISTRY_ERROR:+ ($REGISTRY_ERROR)}"
        echo "    Run ./scripts/setup-servers.sh once to create it."
        ok=false
    elif ! this_server_listed; then
        echo -e "  ${RED}✗${NC} This server (${THIS_SERVER:-not set}) isn't in the registry"
        echo "    Run ./scripts/setup-servers.sh → Join."
        ok=false
    else
        echo -e "  ${GREEN}✓${NC} Multi-server mode active (this server: $THIS_SERVER)"
        # Before anything stops: saving the move must not overwrite a newer list.
        if check_registry_current; then
            echo -e "  ${GREEN}✓${NC} Server list up to date with the other servers"
        else
            ok=false
        fi
    fi

    # ssh
    if command -v ssh &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} ssh available"
    else
        echo -e "  ${RED}✗${NC} ssh not found"
        ok=false
    fi

    # container runtime
    if runtime_chosen && runtime_installed; then
        echo -e "  ${GREEN}✓${NC} $(runtime_label)"
    else
        echo -e "  ${RED}✗${NC} $(runtime_problem | head -1)"
        ok=false
    fi

    echo

    if [ "$ok" = false ]; then
        echo -e "${RED}Fix the errors above before continuing.${NC}"
        exit 1
    fi
}

# --- Step 1: Select stack ---

select_stack() {
    local available=()
    local options=()
    for stack in "${PLACEABLE_STACKS[@]}"; do
        if is_local_stack "$stack"; then
            local -a services
            IFS=',' read -ra services <<< "${STACK_SERVICES[$stack]:-}"
            local installed=false
            for svc in "${services[@]}"; do
                if [ "$(service_state "$svc")" != "not-installed" ]; then
                    installed=true
                    break
                fi
            done
            if [ "$installed" = true ]; then
                available+=("$stack")
                options+=("${STACK_NAMES[$stack]}")
            fi
        fi
    done

    if [ ${#available[@]} -eq 0 ]; then
        ui_warning "No stacks installed on this server to migrate."
        exit 0
    fi

    local selected
    if [ "$HAS_GUM" = true ]; then
        padded=("${options[@]}")
        ui_pad_all padded
        selected=$(printf '%s\n' "${padded[@]}" | gum choose \
            --header="Which stack to migrate?" --header.foreground="111" --limit=1 --height=15) || { echo "Cancelled."; exit 0; }
        selected=$(ui_rtrim "$selected")
    else
        echo -e "  ${BOLD}Which stack to migrate?${NC}"
        echo
        local j=1
        for opt in "${options[@]}"; do
            echo -e "    ${CYAN}$j${NC}) $opt"
            j=$((j + 1))
        done
        echo -e "    ${DIM}q) Quit${NC}"
        echo
        local choice
        read -rp "  Choose: " choice
        case "$choice" in
            q|Q) echo "Bye."; exit 0 ;;
            *)
                if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#options[@]} ]; then
                    selected="${options[$((choice - 1))]}"
                else
                    echo "  Invalid choice."; exit 1
                fi ;;
        esac
    fi

    for (( i=0; i<${#options[@]}; i++ )); do
        if [ "${options[$i]}" = "$selected" ]; then
            SELECTED_STACK="${available[$i]}"
            break
        fi
    done

    echo
    echo -e "  Selected: ${GREEN}${STACK_NAMES[$SELECTED_STACK]}${NC}"
    echo
}

# --- Step 2: Select destination server ---

select_destination() {
    local name
    local -a names=() labels=()
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "$THIS_SERVER" ] && continue
        names+=("$name")
        labels+=("$name (${SERVER_ADDR[$name]}) — $(stacks_on_server "$name" | sed 's/^$/no stacks/')")
    done

    if [ ${#names[@]} -eq 0 ]; then
        ui_error "No other servers configured."
        exit 1
    fi

    local selected i
    selected=$(ui_choose "Select destination server" "${labels[@]}") || { echo "Cancelled."; exit 0; }
    for i in "${!labels[@]}"; do
        [ "${labels[$i]}" = "$selected" ] && DEST_SERVER_NAME="${names[$i]}"
    done
    DEST_SERVER_IP="${SERVER_ADDR[$DEST_SERVER_NAME]}"

    echo
    echo -e "  Destination: ${GREEN}${DEST_SERVER_NAME}${NC} (${DEST_SERVER_IP})"
    echo
}

# --- Step 3: Verify SSH and the repo on the destination (from the registry) ---

verify_ssh() {
    SSH_USER="${SERVER_SSH_USER[$DEST_SERVER_NAME]}"
    REMOTE_PROJECT_DIR="${SERVER_REPO[$DEST_SERVER_NAME]}"
    SSH_TARGET="${SSH_USER}@${DEST_SERVER_IP}"

    echo -e "Testing SSH connection to ${CYAN}${SSH_TARGET}${NC}..."

    # Single SSH call: if the repo check succeeds, connectivity is proven too
    if server_ssh "$DEST_SERVER_NAME" "test -x '${REMOTE_PROJECT_DIR}/scripts/sync-servers.sh'" </dev/null 2>/dev/null; then
        echo -e "  ${GREEN}✓${NC} SSH connection successful"
        echo -e "  ${GREEN}✓${NC} Repository found on destination"
    elif server_ssh "$DEST_SERVER_NAME" true </dev/null 2>/dev/null; then
        echo -e "  ${GREEN}✓${NC} SSH connection successful"
        echo -e "  ${RED}✗${NC} No up-to-date repository at ${REMOTE_PROJECT_DIR} on ${DEST_SERVER_NAME}"
        echo "    Clone it there, or git pull."
        exit 1
    else
        echo -e "  ${RED}✗${NC} Cannot connect to ${SSH_TARGET}"
        echo "    Make sure SSH key-based auth is set up (the SSH user is in the server registry)."
        exit 1
    fi

    echo
}

# The destination must run Docker the SSH user can reach. The remote commands run
# without a terminal, so "needs-sudo" (rootful Docker, user not in the docker group)
# can't work either: sudo has nobody to ask for a password.
verify_destination_runtime() {
    local probe line status="" rt_name="" ps_out ps_cmd ps_rc
    echo -e "Checking Docker on ${CYAN}${DEST_SERVER_NAME}${NC}..."
    if ! probe=$(server_ssh "$DEST_SERVER_NAME" "cd '${REMOTE_PROJECT_DIR}' && ./scripts/servers.sh --probe" </dev/null 2>/dev/null); then
        ui_error "Cannot check the container runtime on ${DEST_SERVER_NAME}."
        echo "    Update the repository there (git pull), then try again. Nothing was stopped."
        exit 1
    fi
    while IFS= read -r line; do
        case "$line" in
            "runtime "*) read -r _ status rt_name _ <<< "$line" ;;
        esac
    done <<< "$probe"
    if [ "$status" != "ok" ]; then
        ui_error "Docker isn't ready on ${DEST_SERVER_NAME} (runtime status: ${status:-unknown})."
        echo "    Set it up there (./scripts/setup-docker.sh), then try again. Nothing was stopped."
        exit 1
    fi
    if [ "$rt_name" != "docker" ]; then
        ui_error "${DEST_SERVER_NAME} doesn't run Docker (it runs: ${rt_name:-unknown})."
        echo "    Update the repository there (git pull) and move it to Docker, then try again. Nothing was stopped."
        exit 1
    fi
    # "ok" only says the socket exists; ask the daemon.
    # The destination's own Docker, confirmed, whatever its login shell sets.
    # A repo older than this check lacks the functions: refuse (exit 42).
    ps_cmd="cd '${REMOTE_PROJECT_DIR}' && source scripts/lib-ai-engineering-lab.sh >/dev/null"
    ps_cmd+=" && { declare -F use_lab_docker_endpoint >/dev/null && declare -F engine_identity_problem >/dev/null || exit 42; }"
    ps_cmd+=" && use_lab_docker_endpoint && require_reachable_runtime && engine ps -q"
    # bash -c: the remote login shell may be sh, which has no `source`.
    ps_rc=0
    ps_out=$(server_ssh "$DEST_SERVER_NAME" "bash -c $(printf '%q' "$ps_cmd")" </dev/null 2>&1) || ps_rc=$?
    if [ "$ps_rc" -eq 42 ]; then
        ui_error "The repository on ${DEST_SERVER_NAME} is too old to check its Docker safely."
        echo "    Update that server first (git pull there), then try again. Nothing was stopped."
        exit 1
    elif [ "$ps_rc" -ne 0 ]; then
        ui_error "Docker on ${DEST_SERVER_NAME} doesn't answer, or isn't confirmed to be Docker."
        [ -n "$ps_out" ] && printf '%s\n' "$ps_out" | sed 's/^/    /' >&2
        echo "    Nothing was stopped."
        exit 1
    fi
    echo -e "  ${GREEN}✓${NC} Docker is ready on ${DEST_SERVER_NAME}"
    echo
}

# --- Confirmation ---

confirm_migration() {
    local -a volumes
    IFS=',' read -ra volumes <<< "${STACK_VOLUMES[$SELECTED_STACK]:-}"

    ui_section "Migration Summary"
    echo
    echo "  Stack:       ${STACK_NAMES[$SELECTED_STACK]}"
    echo "  From:        ${THIS_SERVER} (this server)"
    echo "  To:          ${DEST_SERVER_NAME} (${DEST_SERVER_IP})"
    echo "  SSH target:  ${SSH_TARGET}"
    echo "  Remote repo: ${REMOTE_PROJECT_DIR}"
    echo "  Volumes:     ${volumes[*]}"
    echo

    if ! ui_confirm "Proceed with migration?"; then
        echo "  Aborted."
        exit 0
    fi
    echo
}

# --- Step 4: Stop stack on source ---

stop_source_stack() {
    echo -e "${CYAN}Step 1/4: Stopping ${STACK_NAMES[$SELECTED_STACK]} on source...${NC}"

    local -a services
    IFS=',' read -ra services <<< "${STACK_SERVICES[$SELECTED_STACK]:-}"

    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        service_ctl stop "$svc" 2>/dev/null || true
    done

    echo -e "  ${GREEN}Services stopped.${NC}"
    echo
}

# --- Step 5: Transfer volume data ---

transfer_volumes() {
    echo -e "${CYAN}Step 2/4: Transferring volume data...${NC}"

    local -a volumes
    IFS=',' read -ra volumes <<< "${STACK_VOLUMES[$SELECTED_STACK]:-}"

    # Stream each volume as a tar archive through helper containers on both
    # ends. The destination runs its own lib-ai-engineering-lab.sh, so it uses its own
    # Docker setup (rootful or rootless).
    # (A rootful Docker destination needs the SSH user in the docker group.)
    for vol in "${volumes[@]}"; do
        if ! engine volume inspect "$vol" &>/dev/null; then
            echo -e "  ${YELLOW}Skipping $vol (volume not found locally)${NC}"
            continue
        fi

        local remote_cmd="cd '${REMOTE_PROJECT_DIR}' && source scripts/lib-ai-engineering-lab.sh >/dev/null"
        remote_cmd+=" && use_lab_docker_endpoint >/dev/null && require_reachable_runtime"
        remote_cmd+=" && { engine volume inspect '$vol' >/dev/null 2>&1 || engine volume create '$vol' >/dev/null; }"
        remote_cmd+=" && engine run --rm -i -v '$vol:/data' \"\$HELPER_IMAGE\" tar xzf - -C /data"

        echo "  Transferring $vol → ${SSH_TARGET}..."
        # shellcheck disable=SC2029  # remote_cmd is built locally and quoted with %q
        if ! engine run --rm -v "$vol:/data:ro" "$HELPER_IMAGE" tar czf - -C /data . \
            | ssh "$SSH_TARGET" "bash -c $(printf '%q' "$remote_cmd")"; then
            ui_error "Moving $vol to ${DEST_SERVER_NAME} failed."
            ui_error "${STACK_NAMES[$SELECTED_STACK]} is stopped on this server."
            ui_error "Its data is intact and the server list is unchanged."
            echo "  A partial copy may be left in the volume on ${DEST_SERVER_NAME}." >&2
            echo "  Before trying again, remove it there: docker volume rm $vol" \
                "(on ${DEST_SERVER_NAME};" >&2
            echo "  \`sudo docker ...\` if your user isn't in the docker group there)," >&2
            echo "  because a retry merges into whatever is already in the volume." >&2
            echo "  To start it here again: ./scripts/install-${SELECTED_STACK}.sh" >&2
            exit 1
        fi

        echo -e "  ${GREEN}$vol transferred.${NC}"
    done

    echo
}

# --- Step 6: Install stack on destination ---

install_on_destination() {
    echo -e "${CYAN}Step 3/4: Installing ${STACK_NAMES[$SELECTED_STACK]} on destination...${NC}"

    local install_script="${STACK_SCRIPTS[$SELECTED_STACK]}"

    # Pinned to the destination's own Docker, like the transfer.
    local remote_cmd="cd '${REMOTE_PROJECT_DIR}' && source scripts/lib-ai-engineering-lab.sh >/dev/null"
    remote_cmd+=" && use_lab_docker_endpoint >/dev/null && require_reachable_runtime && ./scripts/${install_script}"
    # shellcheck disable=SC2029  # remote_cmd is built locally and quoted with %q
    ssh "$SSH_TARGET" "bash -c $(printf '%q' "$remote_cmd")"

    echo -e "  ${GREEN}Stack installed on ${DEST_SERVER_NAME}.${NC}"
    echo
}

# --- Step 7: Record the move in the registry and copy it to every server ---

update_configs() {
    echo -e "${CYAN}Step 4/4: Updating the server registry...${NC}"

    registry_place_stack "$SELECTED_STACK" "$DEST_SERVER_NAME"
    if ! write_registry; then
        ui_error "Couldn't write $AI_ENGINEERING_LAB_SERVERS"
        echo "    The stack runs on ${DEST_SERVER_NAME}; place it there with ./scripts/setup-servers.sh."
        return 1
    fi
    echo -e "  ${GREEN}✓${NC} Registry saved (serial $REGISTRY_SERIAL)"
    apply_registry_here

    echo "  Copying it to the other servers..."
    push_registry || true
    echo
}

# --- Main ---

exit_if_no_runtime "migrate"
# The source too: this server's own Docker, confirmed, before anything stops.
use_lab_docker_endpoint
require_reachable_runtime
check_migrate_prerequisites
select_stack
select_destination
verify_ssh
verify_destination_runtime
confirm_migration

stop_source_stack
transfer_volumes
install_on_destination
update_configs

# --- Summary ---

ui_success "Migration complete"
echo
echo "  ${STACK_NAMES[$SELECTED_STACK]} has been migrated"
echo "  from ${THIS_SERVER} to ${DEST_SERVER_NAME}."
echo
echo "  Source services are stopped but volumes are preserved."
echo -e "  To clean up, run: ${CYAN}./scripts/destroy.sh${NC} and select ${STACK_NAMES[$SELECTED_STACK]}"
echo
