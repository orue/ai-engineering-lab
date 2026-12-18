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
    for s in "${PLACEABLE_STACKS[@]}"; do
        [ -n "${STACK_SERVER[$s]:-}" ] || unplaced+="${STACK_NAMES[$s]}, "
    done
    [ -z "$unplaced" ] || echo -e "  ${DIM}Not placed: ${unplaced%, }${NC}"
    echo
}

detect_host() {
    DETECTED_HOSTNAME=$(hostname -s 2>/dev/null || echo "lab")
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
    for s in "${PLACEABLE_STACKS[@]}"; do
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
    while true; do
        ui_section "Proposed placement"
        placement_overview
        echo
        placement_load_overview proposal || true
        echo
        choice=$(ui_choose "Use this placement?" "Accept the proposal" "Change it stack by stack" \
            "Put the stacks not yet placed on one server" \
            "Spread the stacks that aren't installed yet over the servers") || cancelled
        [[ "$choice" == Spread* ]] || break
        PLACE_REBALANCE=true propose_placement
    done
    case "$choice" in
        "Put the stacks"*)
            for name in "${SERVER_NAMES[@]}"; do labels+=("$name (${SERVER_ADDR[$name]})"); done
            name=$(ui_choose "Which server?" "${labels[@]}") || cancelled
            name="${name%% (*}"
            for s in "${PLACEABLE_STACKS[@]}"; do
                case "${PLACE_WHY[$s]:-}" in
                    "installed there" | "already placed there") registry_place_stack "$s" "${PLACE[$s]}" ;;
                    "external S3 provider") registry_place_stack "$s" "" ;;
                    *) registry_place_stack "$s" "$name" ;;
                esac
            done ;;
        *)
            for s in "${PLACEABLE_STACKS[@]}"; do registry_place_stack "$s" "${PLACE[$s]:-}"; done
            if [ "$choice" = "Change it stack by stack" ]; then
                echo
                place_stacks
            fi ;;
    esac
}

# Save the registry here, apply it, and copy it to the other servers.
save_and_push() {
    echo
    echo "Setting up SSH with the other servers..."
    link_servers || true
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
    apply_registry_here
    echo
    echo "Copying it to the other servers..."
    push_registry || true
    echo
    offer_cross_server_ports
}

# --- Setup flows ---

# Take this machine back to single-server mode. In multi-server mode it first
# offers to take this server off the other servers' lists too (run from one of
# them, so every server's copy changes together); without that, they keep
# listing it.
setup_single() {
    local others=0 name here_stacks
    if [ "$REGISTRY_SOURCE" = file ]; then
        echo
        here_stacks=$(stacks_on_server "${THIS_SERVER:-}")
        for name in "${SERVER_NAMES[@]}"; do
            [ "$name" = "${THIS_SERVER:-}" ] || others=$((others + 1))
        done
        echo "Leaving multi-server mode on this machine means:"
        echo "  - this machine stops using the server list and treats every stack as local;"
        echo "  - nothing is stopped or deleted: stacks and data here stay as they are;"
        echo "  - stacks placed on other servers are NOT moved (see Migrate a stack first)."
        [ -z "$here_stacks" ] || echo "  - ${here_stacks} come off the list if you also remove this server from the others."
        echo
        confirm_or_exit "Switch this server to single-server mode?"
        if [ "$others" -gt 0 ] && this_server_listed; then
            if ui_confirm "Also remove this server from the other servers' lists?" Yes; then
                remove_self_from_others || \
                    ui_warning "The others still list ${THIS_SERVER}; remove it from one of them with ./scripts/servers.sh remove ${THIS_SERVER} --unplace."
            else
                echo "    The other servers keep listing ${THIS_SERVER:-this server}."
            fi
        fi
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

# Ask another server to remove this one from the shared list. That server
# checks every copy, saves the change and sends it to the rest (this machine
# isn't in the list any more, so it isn't sent one).
remove_self_from_others() {
    local name out
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "${THIS_SERVER:-}" ] && continue
        echo "  Asking $name to remove ${THIS_SERVER}..."
        if out=$(server_ssh "$name" \
                "cd ${SERVER_REPO[$name]} && ./scripts/servers.sh remove ${THIS_SERVER} --unplace --yes" \
                </dev/null 2>&1); then
            echo -e "  ${GREEN}✓${NC} Removed from the list on $name and the servers it reached."
            return 0
        fi
        echo -e "  ${RED}✗${NC} $name: $(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1)"
    done
    return 1
}

# First server: define every server, then place the stacks.
setup_new() {
    local count i name addr user repo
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
    save_and_push
}

# A registry exists (or the older layout): place the stacks not placed yet.
setup_edit() {
    local name user repo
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
    save_and_push
}

# Another server already has the registry: copy it and say which server this is.
setup_join() {
    local addr user repo tmp choice name default="" rc=0
    local -a labels=()
    detect_host
    echo
    echo "Copy the server list from a server that already has it (over SSH)."
    echo "If SSH keys aren't set up yet, you're asked for that account's password once."
    echo
    addr=$(ask_registry_field addr "Its address") || cancelled
    user=$(ask_registry_field user "SSH user there" "${USER:-}") || cancelled
    repo=$(ask_registry_field path "Repo path there" "$PROJECT_DIR") || cancelled
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    ensure_ssh_access "$user" "$addr" || rc=$?
    [ "$rc" != 1 ] || exit 1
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
        load_config
        link_servers || true
    else
        ui_error "The server list wasn't taken (see above)."
        exit 1
    fi
}

# --- Main ---

ui_header "AI-LAB — Server Setup"

load_config 2>/dev/null || true
show_current_config

# The server layout doesn't depend on the runtime, so this works before one
# is set up ("Install a stack" asks for one first).
if runtime_chosen && runtime_installed "$AI_ENGINEERING_LAB_RUNTIME"; then
    echo -e "  ${GREEN}✓${NC} $(runtime_label)"
else
    echo -e "  ${DIM}· $(runtime_problem | head -1)${NC}"
fi
echo

if [ "${DEPLOYMENT_MODE:-}" = multi ]; then
    OPT_SINGLE="Leave multi-server mode — back to a single server"
else
    OPT_SINGLE="Single server — everything on this machine"
fi
OPT_NEW="Multi-server — create the server list (first server only)"
OPT_EDIT="Multi-server — place stacks on the servers"
OPT_JOIN="Multi-server — join a server list that already exists"
OPT_REMOVE="Multi-server — remove a server from the list"

echo -e "${BOLD}What each option does${NC}"
echo
echo "  Single server       Everything runs on this machine. No server list, no SSH."
echo "                      Pick this if you have one server."
if [ -n "$REGISTRY_SOURCE" ]; then
    echo "  Place stacks        Change which server each stack is assigned to, or assign the"
    echo "                      ones not placed yet. Use it on any server in the list, e.g. after"
    echo "                      adding a server. It only edits the list: moving a stack that is"
    echo "                      already installed (with its data) is Migrate a stack."
else
    echo "  Create the list     Run ONCE, on the first server. You enter every server's name,"
    echo "                      address, SSH user and repo path, then choose where each stack"
    echo "                      runs. The list is copied to the others over SSH."
fi
echo "  Join                Run on each OTHER server, after the list exists. It copies the"
echo "                      list from a server that has it and asks which entry is this machine."
echo "                      Sets up the SSH keys between the servers (asks for passwords)."
echo "                      Don't use it on the first server, and don't create a second list."
if [ "${DEPLOYMENT_MODE:-}" = multi ] && [ "$REGISTRY_SOURCE" = file ]; then
    echo "  Remove a server     Take another server off the list on all servers (its stacks must"
    echo "                      be migrated away first, or taken off the list if it's gone)."
    echo "  Leave multi-server  Return this machine to single-server mode. Stacks and data stay;"
    echo "                      it can also take itself off the other servers' lists."
fi
echo
echo -e "  ${DIM}Typical order: create the list on server 1, then join on servers 2, 3, ...${NC}"
echo

options=("$OPT_SINGLE")
if [ -n "$REGISTRY_SOURCE" ]; then
    options+=("$OPT_EDIT")
elif [ -z "$REGISTRY_ERROR" ]; then
    # An unreadable registry is replaced only by joining (or single mode), so
    # a new one never starts over at serial 1 beside the others' copies.
    options+=("$OPT_NEW")
fi
options+=("$OPT_JOIN")
if [ "${DEPLOYMENT_MODE:-}" = multi ] && [ "$REGISTRY_SOURCE" = file ] && this_server_listed; then
    options+=("$OPT_REMOVE")
fi

selected=$(ui_choose "How will you deploy?" "${options[@]}") || { echo "Cancelled."; exit 0; }

case "$selected" in
    "$OPT_SINGLE") setup_single ;;
    "$OPT_NEW") setup_new ;;
    "$OPT_EDIT") setup_edit ;;
    "$OPT_JOIN") setup_join ;;
    "$OPT_REMOVE") exec "$SCRIPT_DIR/servers.sh" remove ;;
esac

echo
echo -e "${GREEN}Setup complete.${NC} Run ${CYAN}./ai-engineering-lab.sh${NC} to install stacks."
