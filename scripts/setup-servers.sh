#!/usr/bin/env bash
# setup-servers.sh — Choose single- or multi-server mode and which server runs
# each stack.
#
# Multi-server: the servers and where each stack runs go in the server
# registry, which every server keeps an identical copy of (see the library's
# "Server/deployment helpers" and sync-servers.sh). On the first server, define
# the servers and place the stacks; on each of the others, choose "Join" to copy
# the registry from a server that has it. Running this again on any server
# places stacks that aren't placed yet. A stack installed here moves to another
# server only with migrate.sh, which takes its data along.
#
# Usage: ./scripts/setup-servers.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034  # read by the library's install helpers
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

# --- Helpers ---

cancelled() { echo "  Cancelled."; exit 0; }

confirm_or_exit() {
    if ! ui_confirm "${1:-Continue?}"; then
        echo "  Cancelled."
        exit 0
    fi
}

show_current_config() {
    echo -e "${BLUE}Current configuration:${NC}"
    if [ "${DEPLOYMENT_MODE:-}" != multi ]; then
        echo "  Mode: ${DEPLOYMENT_MODE:-not configured (single server)}"
        echo
        return
    fi
    if [ -n "$REGISTRY_ERROR" ]; then
        echo -e "  ${RED}The server registry can't be read:${NC} $REGISTRY_ERROR"
        echo
        return
    fi
    echo "  Mode: multi-server   This server: ${THIS_SERVER:-not set}"
    if [ "$REGISTRY_SOURCE" = file ]; then
        echo "  Registry: $AI_ENGINEERING_LAB_SERVERS (serial $REGISTRY_SERIAL)"
    else
        echo -e "  ${YELLOW}Older layout in .ai-engineering-lab.conf: saving converts it to the shared registry.${NC}"
    fi
    print_layout
}

print_layout() {
    local name marker stacks
    echo
    for name in "${SERVER_NAMES[@]}"; do
        marker=""
        [ "$name" = "${THIS_SERVER:-}" ] && marker="  ${GREEN}← this machine${NC}"
        stacks=$(stacks_on_server "$name")
        echo -e "  ${BOLD}${name}${NC} (${SERVER_ADDR[$name]}, ${SERVER_SSH_USER[$name]}@…:${SERVER_REPO[$name]})${marker}"
        echo "    Stacks: ${stacks:-none}"
    done
    local s unplaced=""
    for s in "${STACK_ORDER[@]}"; do
        [ -n "${STACK_SERVER[$s]:-}" ] || unplaced+="${STACK_NAMES[$s]}, "
    done
    [ -z "$unplaced" ] || echo -e "  ${DIM}Not placed: ${unplaced%, }${NC}"
    echo
}

detect_host() {
    DETECTED_HOSTNAME=$(hostname -s 2>/dev/null || echo "server1")
    DETECTED_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
    DETECTED_IP="${DETECTED_IP:-127.0.0.1}"
}

# Pick a server for each stack. Stacks already placed keep their server unless
# changed here, which only changes the record: one installed on this machine
# can't be moved away (that's migrate.sh's job).
place_stacks() {
    local s cur choice name
    local -a labels names
    echo "Where does each stack run?"
    echo
    for s in "${STACK_ORDER[@]}"; do
        cur="${STACK_SERVER[$s]:-}"
        labels=() names=()
        if [ -n "$cur" ]; then
            labels+=("Keep on $cur"); names+=("$cur")
        fi
        # This machine first, then the others in registry order.
        for name in "$THIS_SERVER" "${SERVER_NAMES[@]}"; do
            [ "$name" = "$cur" ] && continue
            [[ " ${names[*]} " == *" $name "* ]] && continue
            labels+=("$name (${SERVER_ADDR[$name]})"); names+=("$name")
        done
        labels+=("Not used"); names+=("")
        choice=$(ui_choose "${STACK_NAMES[$s]}: which server?" "${labels[@]}") || cancelled
        local i new=""
        for i in "${!labels[@]}"; do
            [ "${labels[$i]}" = "$choice" ] && new="${names[$i]}"
        done
        if [ "$new" != "$cur" ] && [ "$cur" = "$THIS_SERVER" ] && [ "$(runtime_status)" = ok ] \
                && is_stack_installed "$s"; then
            ui_warning "${STACK_NAMES[$s]} is installed here: move it with \"Migrate a stack to another server\", which takes its data along. Kept on $cur."
            new="$cur"
        elif [ "$new" != "$cur" ] && [ -n "$cur" ]; then
            echo -e "  ${YELLOW}Note:${NC} this only changes the record. If ${STACK_NAMES[$s]} is installed on $cur, migrate it instead."
        fi
        registry_place_stack "$s" "$new"
        echo -e "  ${STACK_NAMES[$s]} → ${new:-not used}"
    done
    echo
}

# Scan the servers and propose where each stack goes; the answer is accepted,
# changed stack by stack, or replaced by "one server". Without a scan, or when
# it's declined, ask stack by stack.
choose_placement() {
    local choice s name
    local -a labels=()
    if ! ui_confirm "Scan the servers and propose where each stack goes?" Yes; then
        place_stacks
        return
    fi
    echo
    if ! fetch_server_profiles; then
        echo
        ui_warning "No server could be scanned: choose for each stack."
        place_stacks
        return
    fi
    propose_placement
    ui_section "Proposed placement"
    placement_overview
    echo
    choice=$(ui_choose "Use this placement?" "Accept the proposal" "Change it stack by stack" \
        "Put the stacks not yet placed on one server") || cancelled
    case "$choice" in
        "Put the stacks"*)
            for name in "${SERVER_NAMES[@]}"; do labels+=("$name (${SERVER_ADDR[$name]})"); done
            name=$(ui_choose "Which server?" "${labels[@]}") || cancelled
            name="${name%% (*}"
            for s in "${STACK_ORDER[@]}"; do
                case "${PLACE_WHY[$s]:-}" in
                    "installed there" | "already placed there") registry_place_stack "$s" "${PLACE[$s]}" ;;
                    "external S3 provider") registry_place_stack "$s" "" ;;
                    *) registry_place_stack "$s" "$name" ;;
                esac
            done ;;
        *)
            for s in "${STACK_ORDER[@]}"; do registry_place_stack "$s" "${PLACE[$s]:-}"; done
            if [ "$choice" = "Change it stack by stack" ]; then
                echo
                place_stacks
            fi ;;
    esac
}

# Save the registry here, apply it, and copy it to the other servers.
save_and_push() {
    local before="$1"
    echo
    echo "Checking the other servers..."
    if ! check_servers_reachable; then
        echo
        echo "  Servers that can't be reached now get the list later: run"
        echo "  ./scripts/sync-servers.sh here once they're set up (repo cloned, SSH key-based)."
        confirm_or_exit "Save anyway?"
    fi
    echo
    write_registry || { ui_error "Couldn't write $AI_ENGINEERING_LAB_SERVERS"; exit 1; }
    set_config_value THIS_SERVER "$THIS_SERVER"
    save_runtime_config
    echo -e "${GREEN}Saved the server registry (serial $REGISTRY_SERIAL).${NC}"
    apply_registry_here "$before"
    echo
    echo "Copying it to the other servers..."
    push_registry || true
    echo
    offer_cross_server_ports
}

# --- Setup flows ---

setup_single() {
    if [ "$REGISTRY_SOURCE" = file ]; then
        echo
        ui_warning "This server leaves the multi-server setup only here: the other servers still list it."
        echo "    Stacks placed on other servers will be treated as installable here."
        confirm_or_exit "Switch this server to single-server mode?"
        rm -f "$AI_ENGINEERING_LAB_SERVERS"
        rm -rf "${AI_ENGINEERING_LAB_SERVER_PROFILES:?}"
    fi
    if [ -f "$AI_ENGINEERING_LAB_CONF" ]; then
        sed -i -E '/^(SERVER_COUNT|SERVER_[0-9]+_(NAME|IP|STACKS))=/d' "$AI_ENGINEERING_LAB_CONF"
    fi
    unset_config_value THIS_SERVER
    set_config_value DEPLOYMENT_MODE single
    save_runtime_config
    unset_state REGISTRY_UNSYNCED
    echo
    echo -e "${GREEN}Single-server mode:${NC} all stacks run on this machine."
}

# First server: define every server, then place the stacks.
setup_new() {
    local before="$1" count i name addr user repo
    detect_host
    _registry_reset
    echo
    echo "First this machine. The other servers reach it over SSH, so give the"
    echo "address, user and repo path they should use. A private or VPN address is best."
    echo
    name=$(ask_registry_field name "This machine's name" "$DETECTED_HOSTNAME") || cancelled
    addr=$(ask_registry_field addr "Its address" "$DETECTED_IP") || cancelled
    user=$(ask_registry_field user "SSH user here" "${USER:-}") || cancelled
    repo=$(ask_registry_field path "Repo path here" "$PROJECT_DIR") || cancelled
    registry_set_server "$name" "$addr" "$user" "$repo"
    THIS_SERVER="$name"

    while true; do
        count=$(ui_input "How many servers in all" "2") || cancelled
        [[ "$count" =~ ^[0-9]+$ ]] && [ "$count" -ge 2 ] && [ "$count" -le 64 ] && break
        echo "  A number from 2 to 64."
    done
    for (( i=2; i<=count; i++ )); do
        echo
        echo "Another server ($i of $count):"
        while true; do
            name=$(ask_registry_field name "Name") || cancelled
            addr=$(ask_registry_field addr "Address") || cancelled
            user=$(ask_registry_field user "SSH user" "${USER:-}") || cancelled
            repo=$(ask_registry_field path "Repo path" "$PROJECT_DIR") || cancelled
            if [ -n "${SERVER_ADDR[$name]:-}" ]; then
                echo "  There's already a server named $name."
                continue
            fi
            registry_set_server "$name" "$addr" "$user" "$repo" && break
        done
    done
    echo
    choose_placement
    ui_section "Summary"
    print_layout
    confirm_or_exit "Save this configuration?"
    save_and_push "$before"
}

# A registry exists (or the older layout): place the stacks not placed yet.
setup_edit() {
    local before="$1" name user repo
    if ! this_server_listed; then
        ui_error "This machine (${THIS_SERVER:-not set}) isn't in the registry."
        echo "    Choose \"Join\" to take its place, or add it from a server in the registry."
        exit 1
    fi
    echo
    echo "Checking the other servers' copies of the server list..."
    check_registry_current || exit 1
    if [ "$REGISTRY_SOURCE" = legacy ]; then
        echo
        echo "The older layout has no SSH details. How does this server reach the others?"
        for name in "${SERVER_NAMES[@]}"; do
            [ "$name" = "$THIS_SERVER" ] && continue
            echo
            user=$(ask_registry_field user "$name SSH user" "${SERVER_SSH_USER[$name]}") || cancelled
            repo=$(ask_registry_field path "$name repo path" "${SERVER_REPO[$name]}") || cancelled
            registry_set_server "$name" "${SERVER_ADDR[$name]}" "$user" "$repo"
        done
        echo
    fi
    echo -e "${DIM}To add or remove a server: ./scripts/servers.sh (menu: Add, remove or check servers).${NC}"
    echo
    choose_placement
    ui_section "Summary"
    print_layout
    confirm_or_exit "Save this configuration?"
    save_and_push "$before"
}

# Another server already has the registry: copy it and say which server this is.
setup_join() {
    local addr user repo tmp choice name default=""
    local -a labels=()
    detect_host
    echo
    echo "Copy the server list from a server that already has it (over SSH)."
    echo
    addr=$(ask_registry_field addr "Its address") || cancelled
    user=$(ask_registry_field user "SSH user there" "${USER:-}") || cancelled
    repo=$(ask_registry_field path "Repo path there" "$PROJECT_DIR") || cancelled
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    fetch_registry "$user" "$addr" "$repo" "$tmp" || exit 1

    parse_registry "$tmp"
    for name in "${SERVER_NAMES[@]}"; do
        if [ "${SERVER_ADDR[$name]}" = "$DETECTED_IP" ] || [ "$name" = "$DETECTED_HOSTNAME" ]; then
            default="$name"
        fi
    done
    [ -z "$default" ] || labels+=("$default (${SERVER_ADDR[$default]}) — detected")
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "$default" ] || labels+=("$name (${SERVER_ADDR[$name]})")
    done
    echo
    choice=$(ui_choose "Which of these servers is this machine?" "${labels[@]}") || cancelled
    name="${choice%% (*}"

    load_config 2>/dev/null || true
    if [ "${DEPLOYMENT_MODE:-}" = multi ] && [ -n "${THIS_SERVER:-}" ] && [ "$THIS_SERVER" != "$name" ]; then
        confirm_or_exit "This machine was recorded as $THIS_SERVER. Make it $name?"
        unset_config_value THIS_SERVER
    fi
    echo
    if receive_registry "$tmp" "$name"; then
        save_runtime_config
        echo -e "${GREEN}Joined as $name.${NC}"
    else
        ui_error "The server list wasn't taken (see above)."
        exit 1
    fi
}

# --- Main ---

ui_header "AI-LAB — Server Setup"

load_config 2>/dev/null || true
show_current_config
BEFORE=$(registry_hosts_fingerprint)

# The server layout doesn't depend on the runtime, so this works before one
# is set up ("Install a stack" asks for one first).
if runtime_chosen && runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; then
    echo -e "  ${GREEN}✓${NC} $(runtime_label)"
else
    echo -e "  ${DIM}· $(runtime_problem | head -1)${NC}"
fi
echo

OPT_SINGLE="Single server — everything on this machine"
OPT_NEW="Multi-server — define the servers (first server)"
OPT_EDIT="Multi-server — place stacks on the servers"
OPT_JOIN="Multi-server — join servers already set up (copy their list)"
options=("$OPT_SINGLE")
if [ -n "$REGISTRY_SOURCE" ]; then
    options+=("$OPT_EDIT")
elif [ -z "$REGISTRY_ERROR" ]; then
    # An unreadable registry is replaced only by joining (or single mode), so
    # a new one never starts over at serial 1 beside the others' copies.
    options+=("$OPT_NEW")
fi
options+=("$OPT_JOIN")

selected=$(ui_choose "How will you deploy?" "${options[@]}") || { echo "Cancelled."; exit 0; }

case "$selected" in
    "$OPT_SINGLE") setup_single ;;
    "$OPT_NEW") setup_new "$BEFORE" ;;
    "$OPT_EDIT") setup_edit "$BEFORE" ;;
    "$OPT_JOIN") setup_join ;;
esac

echo
echo -e "${GREEN}Setup complete.${NC} Run ${CYAN}./ai-engineering-lab.sh${NC} to install stacks."
