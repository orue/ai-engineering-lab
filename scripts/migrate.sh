#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

ui_header "Homelab Containers — Migrate"

# Stack data is defined in lib-homelab.sh (single source of truth)

# --- Prerequisite checks ---

check_migrate_prerequisites() {
    local ok=true

    echo "Checking prerequisites..."
    echo

    # Multi-server mode
    if load_config 2>/dev/null && [ "${DEPLOYMENT_MODE:-single}" = "multi" ]; then
        echo -e "  ${GREEN}✓${NC} Multi-server mode active"
    else
        echo -e "  ${RED}✗${NC} Multi-server mode not active"
        echo "    Migration requires multi-server mode. Run: ./scripts/setup-servers.sh"
        ok=false
    fi

    # ssh
    if command -v ssh &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} ssh available"
    else
        echo -e "  ${RED}✗${NC} ssh not found"
        ok=false
    fi

    # container runtime
    if runtime_chosen && runtime_installed "$HOMELAB_RUNTIME"; then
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
    for stack in "${STACK_ORDER[@]}"; do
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
        selected=$(printf '%s\n' "${options[@]}" | gum filter \
            --header="Which stack to migrate?" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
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
    local available_servers=()
    local server_labels=()
    for (( s=1; s<=SERVER_COUNT; s++ )); do
        local name_var="SERVER_${s}_NAME"
        if [ "${!name_var}" != "$THIS_SERVER" ]; then
            available_servers+=("$s")
            local ip_var="SERVER_${s}_IP"
            local stacks_var="SERVER_${s}_STACKS"
            server_labels+=("${!name_var} (${!ip_var}) — ${!stacks_var}")
        fi
    done

    if [ ${#available_servers[@]} -eq 0 ]; then
        ui_error "No other servers configured."
        exit 1
    fi

    local selected
    if [ "$HAS_GUM" = true ]; then
        selected=$(printf '%s\n' "${server_labels[@]}" | gum filter \
            --header="Select destination server" --header.foreground="111" --limit=1) || { echo "Cancelled."; exit 0; }
    else
        echo -e "  ${BOLD}Select destination server:${NC}"
        echo
        local j=1
        for lbl in "${server_labels[@]}"; do
            echo -e "    ${CYAN}$j${NC}) $lbl"
            j=$((j + 1))
        done
        echo -e "    ${DIM}q) Quit${NC}"
        echo
        local choice
        read -rp "  Choose: " choice
        case "$choice" in
            q|Q) echo "Bye."; exit 0 ;;
            *)
                if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#server_labels[@]} ]; then
                    selected="${server_labels[$((choice - 1))]}"
                else
                    echo "  Invalid choice."; exit 1
                fi ;;
        esac
    fi

    for (( i=0; i<${#server_labels[@]}; i++ )); do
        if [ "${server_labels[$i]}" = "$selected" ]; then
            local server_idx="${available_servers[$i]}"
            local name_var="SERVER_${server_idx}_NAME"
            local ip_var="SERVER_${server_idx}_IP"
            DEST_SERVER_IDX="$server_idx"
            DEST_SERVER_NAME="${!name_var}"
            DEST_SERVER_IP="${!ip_var}"
            break
        fi
    done

    echo
    echo -e "  Destination: ${GREEN}${DEST_SERVER_NAME}${NC} (${DEST_SERVER_IP})"
    echo
}

# --- Step 3: Get SSH details and verify connectivity ---

verify_ssh() {
    if [ "$HAS_GUM" = true ]; then
        SSH_USER=$(ui_input "SSH user for ${DEST_SERVER_NAME}" "$USER")
        REMOTE_PROJECT_DIR=$(ui_input "Repo path on ${DEST_SERVER_NAME}" "$PROJECT_DIR")
    else
        local ssh_user remote_path
        read -rp "  SSH user for ${DEST_SERVER_NAME} [${USER}]: " ssh_user
        SSH_USER="${ssh_user:-$USER}"
        read -rp "  Repo path on ${DEST_SERVER_NAME} [${PROJECT_DIR}]: " remote_path
        REMOTE_PROJECT_DIR="${remote_path:-$PROJECT_DIR}"
    fi

    SSH_TARGET="${SSH_USER}@${DEST_SERVER_IP}"

    echo
    echo -e "Testing SSH connection to ${CYAN}${SSH_TARGET}${NC}..."

    # Single SSH call: if the repo check succeeds, connectivity is proven too
    if ssh -o ConnectTimeout=5 -o BatchMode=yes "$SSH_TARGET" "test -d '${REMOTE_PROJECT_DIR}/scripts'" 2>/dev/null; then
        echo -e "  ${GREEN}✓${NC} SSH connection successful"
        echo -e "  ${GREEN}✓${NC} Repository found on destination"
    elif ssh -o ConnectTimeout=5 -o BatchMode=yes "$SSH_TARGET" true 2>/dev/null; then
        echo -e "  ${GREEN}✓${NC} SSH connection successful"
        echo -e "  ${RED}✗${NC} Repository not found at ${REMOTE_PROJECT_DIR} on ${DEST_SERVER_NAME}"
        echo "    Clone the repo on the destination first."
        exit 1
    else
        echo -e "  ${RED}✗${NC} Cannot connect to ${SSH_TARGET}"
        echo "    Make sure SSH key-based auth is set up."
        exit 1
    fi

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
    # ends. The destination runs its own lib-homelab.sh, so it uses whichever
    # runtime it has — a Podman source can migrate to a Docker destination.
    # (A rootful Docker destination needs the SSH user in the docker group.)
    for vol in "${volumes[@]}"; do
        if ! engine volume inspect "$vol" &>/dev/null; then
            echo -e "  ${YELLOW}Skipping $vol (volume not found locally)${NC}"
            continue
        fi

        local remote_cmd="cd '${REMOTE_PROJECT_DIR}' && source scripts/lib-homelab.sh >/dev/null"
        remote_cmd+=" && { engine volume inspect '$vol' >/dev/null 2>&1 || engine volume create '$vol' >/dev/null; }"
        remote_cmd+=" && engine run --rm -i -v '$vol:/data' \"\$HELPER_IMAGE\" tar xzf - -C /data"

        echo "  Transferring $vol → ${SSH_TARGET}..."
        # shellcheck disable=SC2029  # remote_cmd is built locally and quoted with %q
        engine run --rm -v "$vol:/data:ro" "$HELPER_IMAGE" tar czf - -C /data . \
            | ssh "$SSH_TARGET" "bash -c $(printf '%q' "$remote_cmd")"

        echo -e "  ${GREEN}$vol transferred.${NC}"
    done

    echo
}

# --- Step 6: Install stack on destination ---

install_on_destination() {
    echo -e "${CYAN}Step 3/4: Installing ${STACK_NAMES[$SELECTED_STACK]} on destination...${NC}"

    local install_script="${STACK_SCRIPTS[$SELECTED_STACK]}"

    # shellcheck disable=SC2029  # expanded locally on purpose
    ssh "$SSH_TARGET" "cd '${REMOTE_PROJECT_DIR}' && ./scripts/${install_script}"

    echo -e "  ${GREEN}Stack installed on ${DEST_SERVER_NAME}.${NC}"
    echo
}

# --- Step 7: Update config on both servers ---

update_configs() {
    echo -e "${CYAN}Step 4/4: Updating server configuration...${NC}"

    # Find source and destination server indices
    local src_idx=""
    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local name_var="SERVER_${i}_NAME"
        if [ "${!name_var}" = "$THIS_SERVER" ]; then
            src_idx="$i"
            break
        fi
    done

    if [ -z "$src_idx" ]; then
        echo -e "  ${RED}Could not find source server in config.${NC}"
        return 1
    fi

    local src_stacks_var="SERVER_${src_idx}_STACKS"
    local dest_stacks_var="SERVER_${DEST_SERVER_IDX}_STACKS"
    local src_stacks="${!src_stacks_var}"
    local dest_stacks="${!dest_stacks_var}"

    # Remove stack from source server's list
    local new_src_stacks
    new_src_stacks=$(echo "$src_stacks" | tr ',' '\n' | grep -v "^${SELECTED_STACK}$" | paste -sd ',' -)

    # Add stack to destination server's list
    local new_dest_stacks
    if [ -n "$dest_stacks" ]; then
        new_dest_stacks="${dest_stacks},${SELECTED_STACK}"
    else
        new_dest_stacks="$SELECTED_STACK"
    fi

    # Update the variables
    printf -v "SERVER_${src_idx}_STACKS" '%s' "$new_src_stacks"
    printf -v "SERVER_${DEST_SERVER_IDX}_STACKS" '%s' "$new_dest_stacks"

    # Write config locally
    write_local_config
    update_env_hosts

    # Write config on destination and update env hosts in a single SSH call.
    # Generate with THIS_SERVER set to destination name so no sed fixup is needed.
    echo "  Updating config on ${DEST_SERVER_NAME}..."
    local saved_this_server="$THIS_SERVER"
    THIS_SERVER="$DEST_SERVER_NAME"
    # shellcheck disable=SC2029  # REMOTE_PROJECT_DIR is expanded locally on purpose
    generate_config | ssh "$SSH_TARGET" "
        conf=\$HOME/.config/containers/systemd/.homelab.conf
        mkdir -p \"\$(dirname \"\$conf\")\"
        rt_lines=\$(grep -E '^(RUNTIME|DOCKER_MODE)=' \"\$conf\" 2>/dev/null || true)
        cat > \"\$conf\"
        [ -n \"\$rt_lines\" ] && echo \"\$rt_lines\" >> \"\$conf\"
        cd '${REMOTE_PROJECT_DIR}'
        source scripts/lib-homelab.sh
        load_config
        QUADLET_DIR=\$HOME/.config/containers/systemd
        env_file=\$QUADLET_DIR/.env
        if [ -f \"\$env_file\" ] && [ \"\$DEPLOYMENT_MODE\" = \"multi\" ]; then
            for pair in \"POSTGRES_HOST=\$(get_stack_host postgresql)\" \"MONGO_HOST=\$(get_stack_host mongodb)\" \"OLLAMA_HOST=\$(get_stack_host ollama)\"; do
                vn=\"\${pair%%=*}\"; vv=\"\${pair#*=}\"
                if grep -q \"^\${vn}=\" \"\$env_file\" 2>/dev/null; then
                    sed -i \"s|^\${vn}=.*|\${vn}=\${vv}|\" \"\$env_file\"
                elif grep -q \"^#.*\${vn}=\" \"\$env_file\" 2>/dev/null; then
                    sed -i \"s|^#.*\${vn}=.*|\${vn}=\${vv}|\" \"\$env_file\"
                else
                    echo \"\${vn}=\${vv}\" >> \"\$env_file\"
                fi
            done
        fi
    " 2>/dev/null || true
    THIS_SERVER="$saved_this_server"

    echo -e "  ${GREEN}Configuration updated on both servers.${NC}"
    echo
}

# Update cross-server host vars in .env (same logic as setup-servers.sh)
update_env_hosts() {
    local env_file="$QUADLET_DIR/.env"
    [ -f "$env_file" ] || return 0

    if [ "${DEPLOYMENT_MODE}" = "single" ]; then
        return 0
    fi

    local pg_host mongo_host ollama_host
    pg_host=$(get_stack_host "postgresql")
    mongo_host=$(get_stack_host "mongodb")
    ollama_host=$(get_stack_host "ollama")

    for var_pair in "POSTGRES_HOST=$pg_host" "MONGO_HOST=$mongo_host" "OLLAMA_HOST=$ollama_host"; do
        local var_name="${var_pair%%=*}"
        local var_value="${var_pair#*=}"
        if grep -q "^${var_name}=" "$env_file" 2>/dev/null; then
            sed -i.bak "s|^${var_name}=.*|${var_name}=${var_value}|" "$env_file"
        elif grep -q "^#.*${var_name}=" "$env_file" 2>/dev/null; then
            sed -i.bak "s|^#.*${var_name}=.*|${var_name}=${var_value}|" "$env_file"
        else
            echo "${var_name}=${var_value}" >> "$env_file"
        fi
    done
    rm -f "$env_file.bak"

    echo -e "  ${GREEN}Updated cross-server host vars in .env${NC}"
}

# Generate config file content
generate_config() {
    echo "# Homelab Containers — Server Configuration"
    echo "# Generated by migrate.sh"
    echo "DEPLOYMENT_MODE=$DEPLOYMENT_MODE"
    echo "THIS_SERVER=$THIS_SERVER"
    echo "SERVER_COUNT=$SERVER_COUNT"

    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local name_var="SERVER_${i}_NAME"
        local ip_var="SERVER_${i}_IP"
        local stacks_var="SERVER_${i}_STACKS"
        echo "SERVER_${i}_NAME=${!name_var}"
        echo "SERVER_${i}_IP=${!ip_var}"
        echo "SERVER_${i}_STACKS=${!stacks_var}"
    done
}

# Write config locally (same format as setup-servers.sh)
write_local_config() {
    local conf_file="$HOMELAB_CONF"
    mkdir -p "$(dirname "$conf_file")"
    generate_config > "$conf_file"
    save_runtime_config
    echo -e "  ${GREEN}Local config updated.${NC}"
}

# --- Main ---

exit_if_no_runtime "migrate"
check_migrate_prerequisites
select_stack
select_destination
verify_ssh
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
