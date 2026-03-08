#!/usr/bin/env bash
# lib-homelab.sh — Shared helper functions for homelab-containers
# Source this file from install.sh, setup-servers.sh, and install-*.sh scripts.

HOMELAB_CONF="${HOMELAB_CONF:-$HOME/.config/containers/systemd/.homelab.conf}"

# Colors (only define if not already set)
: "${RED:=\033[0;31m}"
: "${GREEN:=\033[0;32m}"
: "${YELLOW:=\033[1;33m}"
: "${BLUE:=\033[0;34m}"
: "${MAGENTA:=\033[0;35m}"
: "${CYAN:=\033[0;36m}"
: "${WHITE:=\033[1;37m}"
: "${DIM:=\033[2m}"
: "${BOLD:=\033[1m}"
: "${NC:=\033[0m}"

# Load the homelab config file into the current shell
load_config() {
    if [ -f "$HOMELAB_CONF" ]; then
        # shellcheck disable=SC1090
        source "$HOMELAB_CONF"
        return 0
    fi
    return 1
}

# Check if a stack is assigned to THIS server (returns 0 = yes, 1 = no)
is_local_stack() {
    local stack="$1"
    load_config 2>/dev/null || return 0  # no config = treat everything as local

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return 0  # single-server: everything is local
    fi

    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local name_var="SERVER_${i}_NAME"
        local stacks_var="SERVER_${i}_STACKS"
        if [ "${!name_var}" = "${THIS_SERVER}" ]; then
            if echo ",${!stacks_var}," | grep -q ",${stack},"; then
                return 0
            fi
        fi
    done
    return 1
}

# Get the IP/host of the server running a given stack (falls back to localhost)
get_stack_host() {
    local stack="$1"
    load_config 2>/dev/null || { echo "localhost"; return; }

    local i
    for (( i=1; i<=SERVER_COUNT; i++ )); do
        local stacks_var="SERVER_${i}_STACKS"
        local ip_var="SERVER_${i}_IP"
        if echo ",${!stacks_var}," | grep -q ",${stack},"; then
            echo "${!ip_var}"
            return
        fi
    done
    echo "localhost"
}

# Print a warning if the user is installing a stack not assigned to this server
check_server_hint() {
    local stack="$1"
    load_config 2>/dev/null || return 0

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return 0
    fi

    if ! is_local_stack "$stack"; then
        local target_host
        target_host=$(get_stack_host "$stack")
        echo -e "${YELLOW}Note:${NC} The '$stack' stack is assigned to ${target_host}, not this server."
        echo "      You can still install it here, but your config says it belongs elsewhere."
        echo
    fi
}

# Validate the .env file: check required vars exist and warn about default passwords
validate_env() {
    local env_file="${1:-$HOME/.config/containers/systemd/.env}"
    [ -f "$env_file" ] || return 0  # no .env file = nothing to validate

    # shellcheck disable=SC1090
    source "$env_file"

    local warnings=0

    # Check required vars are set and non-empty
    local required_vars="POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB PGADMIN_DEFAULT_EMAIL PGADMIN_DEFAULT_PASSWORD MONGO_INITDB_ROOT_USERNAME MONGO_INITDB_ROOT_PASSWORD JUPYTER_TOKEN"
    for var in $required_vars; do
        if [ -z "${!var:-}" ]; then
            echo -e "  ${YELLOW}!${NC} $var is not set in .env"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if passwords still use default changeme_ values
    local password_vars="POSTGRES_PASSWORD PGADMIN_DEFAULT_PASSWORD MONGO_INITDB_ROOT_PASSWORD JUPYTER_TOKEN GF_SECURITY_ADMIN_PASSWORD"
    for var in $password_vars; do
        if [[ "${!var:-}" == changeme_* ]]; then
            echo -e "  ${YELLOW}!${NC} $var still uses the default placeholder — change it before production use"
            warnings=$((warnings + 1))
        fi
    done

    # Warn if a .env exists in the project root (common mistake)
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local project_root
    project_root="$(dirname "$script_dir")"
    if [ -f "$project_root/.env" ]; then
        echo -e "  ${YELLOW}!${NC} Found .env in project root ($project_root/.env)"
        echo -e "    ${DIM}Containers only read from ~/.config/containers/systemd/.env${NC}"
        echo -e "    ${DIM}The project root .env has no effect — edit the copy in the systemd directory${NC}"
        warnings=$((warnings + 1))
    fi

    return 0
}

# Return a colored tag for menu display: [this server] or [servername]
stack_marker() {
    local stack="$1"
    load_config 2>/dev/null || return

    if [ "${DEPLOYMENT_MODE:-single}" = "single" ]; then
        return  # no markers needed in single-server mode
    fi

    if is_local_stack "$stack"; then
        echo -e " ${GREEN}[this server]${NC}"
    else
        local i
        for (( i=1; i<=SERVER_COUNT; i++ )); do
            local stacks_var="SERVER_${i}_STACKS"
            local name_var="SERVER_${i}_NAME"
            if echo ",${!stacks_var}," | grep -q ",${stack},"; then
                echo -e " ${CYAN}[${!name_var}]${NC}"
                return
            fi
        done
    fi
}
