#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-homelab.sh"

echo
echo -e "${BLUE}=== Homelab Containers — Migrate ===${NC}"
echo

# --- Stack data (same as destroy.sh) ---

STACK_ORDER=("postgresql" "webserver" "mongodb" "ollama" "jupyterhub" "python" "dashboard" "caddy-proxy" "monitoring")

declare -A STACK_NAMES=(
    [postgresql]="PostgreSQL + pgAdmin"
    [webserver]="Web Server (Caddy + Node.js)"
    [mongodb]="MongoDB"
    [ollama]="Ollama"
    [jupyterhub]="JupyterHub"
    [python]="Python Backend"
    [dashboard]="Dashboard"
    [caddy-proxy]="Caddy Proxy (TLS)"
    [monitoring]="Monitoring (Prometheus + Grafana)"
)

declare -A STACK_SERVICES=(
    [postgresql]="postgresql.service,pgadmin.service"
    [webserver]="caddy.service,node.service"
    [mongodb]="mongodb.service"
    [ollama]="ollama.service"
    [jupyterhub]="jupyterhub.service"
    [python]="python.service"
    [dashboard]="dashboard.service"
    [caddy-proxy]="caddy-proxy.service"
    [monitoring]="prometheus.service,grafana.service,node-exporter.service,podman-exporter.service"
)

declare -A STACK_VOLUMES=(
    [postgresql]="postgresql-data,pgadmin-data"
    [webserver]="caddy-config,node-app"
    [mongodb]="mongodb-data"
    [ollama]="ollama-data"
    [jupyterhub]="jupyterhub-data"
    [python]="python-app"
    [dashboard]="dashboard-app,dashboard-config"
    [caddy-proxy]="caddy-proxy-data,caddy-proxy-config"
    [monitoring]="prometheus-data,grafana-data"
)

declare -A STACK_SCRIPTS=(
    [postgresql]="install-postgresql.sh"
    [webserver]="install-webserver.sh"
    [mongodb]="install-mongodb.sh"
    [ollama]="install-ollama.sh"
    [jupyterhub]="install-jupyterhub.sh"
    [python]="install-python.sh"
    [dashboard]="install-dashboard.sh"
    [caddy-proxy]="install-caddy-proxy.sh"
    [monitoring]="install-monitoring.sh"
)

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

    # rsync
    if command -v rsync &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} rsync available"
    else
        echo -e "  ${RED}✗${NC} rsync not found"
        echo "    Install with: sudo apt install rsync"
        ok=false
    fi

    # podman
    if command -v podman &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} podman available"
    else
        echo -e "  ${RED}✗${NC} podman not found"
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
    echo "Which stack would you like to migrate?"
    echo

    local available=()
    local i=1
    for stack in "${STACK_ORDER[@]}"; do
        if is_local_stack "$stack"; then
            # Check if any service is installed
            local IFS=','
            local -a services=(${STACK_SERVICES[$stack]})
            unset IFS
            local installed=false
            for svc in "${services[@]}"; do
                if systemctl --user is-enabled "$svc" &>/dev/null 2>&1; then
                    installed=true
                    break
                fi
            done
            if [ "$installed" = true ]; then
                available+=("$stack")
                echo "  $i) ${STACK_NAMES[$stack]}"
                (( i++ ))
            fi
        fi
    done

    if [ ${#available[@]} -eq 0 ]; then
        echo -e "${YELLOW}No stacks installed on this server to migrate.${NC}"
        exit 0
    fi

    echo "  q) Quit"
    echo
    read -rp "Choice: " choice

    if [[ "$choice" == "q" || "$choice" == "Q" ]]; then
        echo "Bye."
        exit 0
    fi

    if ! [[ "$choice" =~ ^[0-9]+$ ]] || [ "$choice" -lt 1 ] || [ "$choice" -gt ${#available[@]} ]; then
        echo "Invalid choice."
        exit 1
    fi

    SELECTED_STACK="${available[$((choice - 1))]}"
    echo
    echo -e "Selected: ${GREEN}${STACK_NAMES[$SELECTED_STACK]}${NC}"
    echo
}

# --- Step 2: Select destination server ---

select_destination() {
    echo "Select destination server:"
    echo

    local available_servers=()
    local i=1
    for (( s=1; s<=SERVER_COUNT; s++ )); do
        local name_var="SERVER_${s}_NAME"
        if [ "${!name_var}" != "$THIS_SERVER" ]; then
            available_servers+=("$s")
            local ip_var="SERVER_${s}_IP"
            local stacks_var="SERVER_${s}_STACKS"
            echo "  $i) ${!name_var} (${!ip_var}) — stacks: ${!stacks_var}"
            (( i++ ))
        fi
    done

    if [ ${#available_servers[@]} -eq 0 ]; then
        echo -e "${RED}No other servers configured.${NC}"
        exit 1
    fi

    echo "  q) Quit"
    echo
    read -rp "Choice: " choice

    if [[ "$choice" == "q" || "$choice" == "Q" ]]; then
        echo "Bye."
        exit 0
    fi

    if ! [[ "$choice" =~ ^[0-9]+$ ]] || [ "$choice" -lt 1 ] || [ "$choice" -gt ${#available_servers[@]} ]; then
        echo "Invalid choice."
        exit 1
    fi

    local server_idx="${available_servers[$((choice - 1))]}"
    local name_var="SERVER_${server_idx}_NAME"
    local ip_var="SERVER_${server_idx}_IP"
    DEST_SERVER_IDX="$server_idx"
    DEST_SERVER_NAME="${!name_var}"
    DEST_SERVER_IP="${!ip_var}"

    echo
    echo -e "Destination: ${GREEN}${DEST_SERVER_NAME}${NC} (${DEST_SERVER_IP})"
    echo
}

# --- Step 3: Get SSH details and verify connectivity ---

verify_ssh() {
    read -rp "SSH user for ${DEST_SERVER_NAME} [${USER}]: " ssh_user
    SSH_USER="${ssh_user:-$USER}"

    read -rp "Repo path on ${DEST_SERVER_NAME} [${PROJECT_DIR}]: " remote_path
    REMOTE_PROJECT_DIR="${remote_path:-$PROJECT_DIR}"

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
    local IFS=','
    local -a volumes=(${STACK_VOLUMES[$SELECTED_STACK]})
    unset IFS

    echo -e "${BLUE}=== Migration Summary ===${NC}"
    echo
    echo "  Stack:       ${STACK_NAMES[$SELECTED_STACK]}"
    echo "  From:        ${THIS_SERVER} (this server)"
    echo "  To:          ${DEST_SERVER_NAME} (${DEST_SERVER_IP})"
    echo "  SSH target:  ${SSH_TARGET}"
    echo "  Remote repo: ${REMOTE_PROJECT_DIR}"
    echo "  Volumes:     ${volumes[*]}"
    echo

    read -rp "Proceed with migration? (y/N) " confirm
    if [[ ! "$confirm" =~ ^[Yy] ]]; then
        echo "Aborted."
        exit 0
    fi
    echo
}

# --- Step 4: Stop stack on source ---

stop_source_stack() {
    echo -e "${CYAN}Step 1/4: Stopping ${STACK_NAMES[$SELECTED_STACK]} on source...${NC}"

    local IFS=','
    local -a services=(${STACK_SERVICES[$SELECTED_STACK]})
    unset IFS

    for svc in "${services[@]}"; do
        echo "  Stopping $svc..."
        systemctl --user stop "$svc" 2>/dev/null || true
    done

    echo -e "  ${GREEN}Services stopped.${NC}"
    echo
}

# --- Step 5: Transfer volume data ---

transfer_volumes() {
    echo -e "${CYAN}Step 2/4: Transferring volume data...${NC}"

    local IFS=','
    local -a volumes=(${STACK_VOLUMES[$SELECTED_STACK]})
    unset IFS

    for vol in "${volumes[@]}"; do
        # Get local mount path (single call — skip if volume doesn't exist)
        local local_path
        if ! local_path=$(podman volume inspect "$vol" --format '{{.Mountpoint}}' 2>/dev/null); then
            echo -e "  ${YELLOW}Skipping $vol (volume not found locally)${NC}"
            continue
        fi

        # Create volume on destination (if needed) and get its mount path in one SSH call
        echo "  Preparing volume $vol on destination..."
        local remote_path
        remote_path=$(ssh "$SSH_TARGET" "podman volume create '$vol' >/dev/null 2>&1 || true; podman volume inspect '$vol' --format '{{.Mountpoint}}'")

        echo "  Syncing $vol..."
        echo "    ${local_path}/ → ${SSH_TARGET}:${remote_path}/"
        rsync -az --info=progress2 "${local_path}/" "${SSH_TARGET}:${remote_path}/"

        echo -e "  ${GREEN}$vol transferred.${NC}"
    done

    echo
}

# --- Step 6: Install stack on destination ---

install_on_destination() {
    echo -e "${CYAN}Step 3/4: Installing ${STACK_NAMES[$SELECTED_STACK]} on destination...${NC}"

    local install_script="${STACK_SCRIPTS[$SELECTED_STACK]}"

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
    generate_config | ssh "$SSH_TARGET" "
        conf=\$HOME/.config/containers/systemd/.homelab.conf
        mkdir -p \"\$(dirname \"\$conf\")\"
        cat > \"\$conf\"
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
    echo -e "  ${GREEN}Local config updated.${NC}"
}

# --- Main ---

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

echo -e "${GREEN}=== Migration complete ===${NC}"
echo
echo "  ${STACK_NAMES[$SELECTED_STACK]} has been migrated"
echo "  from ${THIS_SERVER} to ${DEST_SERVER_NAME}."
echo
echo "  Source services are stopped but volumes are preserved."
echo -e "  To clean up, run: ${CYAN}./scripts/destroy.sh${NC} and select ${STACK_NAMES[$SELECTED_STACK]}"
echo
