#!/usr/bin/env bash
# servers.sh — Add, remove and check the servers of a multi-server setup.
#
# Every change goes in the server registry, is checked first against the other
# servers' copies (a newer one is never overwritten) and is then copied to all
# of them, as setup-servers.sh does.
#
# Usage: ./scripts/servers.sh [command]
#   list               The servers and the stacks placed on each
#   status             Ask every server for its runtime, its stacks' states and
#                      its copy of the server list (exit 1 when one can't answer)
#   add <name> <address> [--user <ssh user>] [--repo <path>] [--force] [--yes]
#                      Add a server. It must answer over SSH with an up-to-date
#                      repo, unless --force (it then gets the list later from
#                      ./scripts/sync-servers.sh)
#   remove <name> [--unplace] [--yes]
#                      Remove a server. Refused while stacks are placed on it;
#                      --unplace takes them off the list instead (their data
#                      stays on that server), e.g. for a server that is gone
#   fix [--yes]        Compare the server list with what the servers really run
#                      and correct the entries that can be (a stack installed
#                      on one server while the list has it on another or none).
#                      Without a terminal and without --yes it only lists them
#                      (exit 1 when something differs)
#   --probe            This server's state, one fact per line (used over SSH)
# Without a command it lists the servers, then offers status, fix, add and
# remove when run in a terminal.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034  # read by the library's install helpers
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

usage() { sed -n '8,27p' "$0" | sed 's/^# \{0,1\}//'; }

cancelled() { echo "  Cancelled."; exit 0; }

# The commands below need a multi-server setup with the shared registry that
# lists this machine.
require_multi() {
    load_config 2>/dev/null || true
    if [ "${DEPLOYMENT_MODE:-single}" != multi ]; then
        ui_error "This server isn't set up for multi-server."
        echo "    Run ./scripts/setup-servers.sh (menu: Set up multi-server mode) first."
        exit 1
    fi
    if [ "$REGISTRY_SOURCE" != file ]; then
        if [ -n "$REGISTRY_ERROR" ]; then
            ui_error "The server registry can't be read: $REGISTRY_ERROR"
        else
            ui_error "No shared server registry yet (older layout in .ai-engineering-lab.conf)."
            echo "    Run ./scripts/setup-servers.sh once to create it."
        fi
        exit 1
    fi
    if ! this_server_listed; then
        ui_error "This server (${THIS_SERVER:-not set}) isn't in the server list."
        echo "    Run ./scripts/setup-servers.sh → Join."
        exit 1
    fi
}

# Save the loaded registry, apply it here and copy it to the other servers.
save_and_push() {
    echo
    write_registry || { ui_error "Couldn't write $AI_ENGINEERING_LAB_SERVERS"; exit 1; }
    echo -e "${GREEN}Saved the server list (serial $REGISTRY_SERIAL).${NC}"
    apply_registry_here
    echo
    echo "Copying it to the other servers..."
    push_registry || true
}

# --- list ---

cmd_list() {
    require_multi
    local name marker stacks
    echo -e "  ${BOLD}Servers${NC} ${DIM}(server list serial $REGISTRY_SERIAL)${NC}"
    echo
    for name in "${SERVER_NAMES[@]}"; do
        marker=""
        [ "$name" = "$THIS_SERVER" ] && marker="  ${GREEN}← this server${NC}"
        stacks=$(stacks_on_server "$name")
        printf "  %-14s %-18s %s" "$name" "${SERVER_ADDR[$name]}" "${SERVER_SSH_USER[$name]}:${SERVER_REPO[$name]}"
        echo -e "$marker"
        echo -e "  ${DIM}               stacks: ${stacks:-none}${NC}"
    done
    echo
}

# --- status ---

cmd_status() {
    require_multi
    local name out k a b rc=0 mismatches their_serial their_this rt_status rt stack st where
    local -A state
    PEER_STATE=() PEER_ANSWERED=()
    for name in "${SERVER_NAMES[@]}"; do
        echo -e "  ${BOLD}${name}${NC} (${SERVER_ADDR[$name]})$([ "$name" = "$THIS_SERVER" ] && echo -e "  ${GREEN}← this server${NC}")"
        if [ "$name" = "$THIS_SERVER" ]; then
            out=$(server_probe)
        elif ! out=$(server_ssh "$name" "cd ${SERVER_REPO[$name]} && ./scripts/servers.sh --probe" </dev/null 2>/dev/null); then
            echo -e "    ${RED}✗${NC} No answer: SSH as ${SERVER_SSH_USER[$name]}, or no up-to-date repo at ${SERVER_REPO[$name]}"
            echo
            rc=1
            continue
        fi
        their_serial=0 their_this=- rt_status=unknown rt=-
        state=()
        while read -r k a b; do
            case "$k" in
                serial) their_serial="$a" ;;
                this) their_this="$a" ;;
                runtime) rt_status="$a" rt="$b" ;;
                stack) state[$a]="$b" ;;
            esac
        done <<< "$out"
        PEER_ANSWERED[$name]=1
        for stack in "${!state[@]}"; do PEER_STATE[$name:$stack]="${state[$stack]}"; done

        if [ "$their_serial" = "$REGISTRY_SERIAL" ]; then
            echo -e "    ${GREEN}✓${NC} Server list: serial $their_serial"
        elif [ "$their_serial" -lt "$REGISTRY_SERIAL" ] 2>/dev/null; then
            echo -e "    ${YELLOW}!${NC} Server list: serial $their_serial, older (here $REGISTRY_SERIAL): run ./scripts/sync-servers.sh here"
            rc=1
        else
            echo -e "    ${YELLOW}!${NC} Server list: serial $their_serial, newer (here $REGISTRY_SERIAL): run ./scripts/sync-servers.sh on $name"
            rc=1
        fi
        if [ "$their_this" != "$name" ]; then
            echo -e "    ${YELLOW}!${NC} It doesn't know it is $name (records: $their_this)"
            rc=1
        fi
        if [ "$rt_status" = ok ]; then
            echo -e "    ${GREEN}✓${NC} Runtime: $rt"
        else
            echo -e "    ${YELLOW}!${NC} Runtime: $rt ($rt_status)"
        fi
        for stack in "${PLACEABLE_STACKS[@]}"; do
            st="${state[$stack]:-unknown}"
            where="${STACK_SERVER[$stack]:-}"
            if [ "$where" = "$name" ]; then
                case "$st" in
                    running) echo -e "    ${GREEN}●${NC} ${STACK_NAMES[$stack]}: running" ;;
                    not-installed) echo -e "    ${DIM}○ ${STACK_NAMES[$stack]}: not installed yet${NC}" ;;
                    *) echo -e "    ${YELLOW}●${NC} ${STACK_NAMES[$stack]}: $st" ;;
                esac
            elif [ "$st" = running ] || [ "$st" = partial ]; then
                # Running where the list doesn't place it: a second copy, or a
                # stack left behind by a move.
                echo -e "    ${RED}●${NC} ${STACK_NAMES[$stack]}: $st here, but placed on ${where:-no server}"
                rc=1
            elif [ "$st" = stopped ]; then
                echo -e "    ${DIM}○ ${STACK_NAMES[$stack]}: stopped here (placed on ${where:-no server}); remove it when its data is no longer needed${NC}"
            fi
        done
        echo
    done
    mismatches=$(placement_mismatches)
    if grep -q '^fixable ' <<< "$mismatches"; then
        echo -e "  ${YELLOW}!${NC} The server list differs from what is installed. Run ./scripts/servers.sh fix to correct it."
        echo
    fi
    return "$rc"
}

# --- fix ---

cmd_fix() {
    local yes=false line kind stack placed where name rc=0
    local -a fixes=() lines=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --yes) yes=true; shift ;;
            *) usage >&2; exit 1 ;;
        esac
    done
    require_multi
    echo "Asking every server what it runs..."
    probe_other_stacks
    record_this_server_states
    if [ -n "$REMOTE_UNREACHABLE" ]; then
        echo -e "  ${YELLOW}!${NC} No answer from: $REMOTE_UNREACHABLE"
    fi
    mapfile -t lines < <(placement_mismatches)
    if [ ${#lines[@]} -eq 0 ]; then
        echo -e "  ${GREEN}✓${NC} The server list matches what the servers run."
        return 0
    fi
    echo
    for line in "${lines[@]}"; do
        read -r kind stack placed where <<< "$line"
        name="${STACK_NAMES[$stack]:-$stack}"
        [ "$placed" != - ] || placed="no server"
        case "$kind" in
            fixable)
                echo -e "  ${YELLOW}!${NC} $name runs on $where, but the server list has it on $placed."
                fixes+=("$stack=$where") ;;
            several)
                echo -e "  ${RED}✗${NC} $name runs on $where (the server list has it on $placed)."
                echo "    A stack belongs on one server. Remove the copy you don't need there, then run this again."
                rc=1 ;;
            duplicate)
                echo -e "  ${YELLOW}!${NC} $name runs on $where, besides $placed where the server list has it."
                echo "    The list isn't changed: if the copy isn't wanted, remove it on the server that shouldn't have it."
                rc=1 ;;
            unknown)
                echo -e "  ${YELLOW}!${NC} $name runs on $where, but the server list has it on $placed and that couldn't be checked."
                echo "    Make sure every server answers (./scripts/servers.sh status), then run this again."
                rc=1 ;;
        esac
    done
    echo
    if [ ${#fixes[@]} -eq 0 ]; then
        return 1
    fi
    if [ "$yes" != true ]; then
        if [ ! -t 0 ]; then
            echo "  Run ./scripts/servers.sh fix in a terminal, or with --yes, to correct the list."
            return 1
        fi
        ui_confirm "Update the server list to match?" || { echo "  Cancelled."; return 1; }
    fi
    save_placements "${fixes[@]}" || return 1
    echo -e "${GREEN}Updated the server list.${NC}"
    return "$rc"
}

# --- add ---

cmd_add() {
    local name="" addr="" user="${USER:-}" repo="$PROJECT_DIR" force=false yes=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --user) user="${2:-}"; shift 2 ;;
            --repo) repo="${2:-}"; shift 2 ;;
            --force) force=true; shift ;;
            --yes) yes=true; shift ;;
            -*) usage >&2; exit 1 ;;
            *)
                if [ -z "$name" ]; then name="$1"
                elif [ -z "$addr" ]; then addr="$1"
                else usage >&2; exit 1
                fi
                shift ;;
        esac
    done
    require_multi

    if [ -z "$name" ] || [ -z "$addr" ]; then
        [ -t 0 ] || { usage >&2; exit 1; }
        name=$(ask_registry_field name "New server's name" "$name") || cancelled
        addr=$(ask_registry_field addr "Its address (how the other servers reach it)" "$addr") || cancelled
        user=$(ask_registry_field user "SSH user there" "$user") || cancelled
        repo=$(ask_registry_field path "Repo path there" "$repo") || cancelled
    fi
    if [ -n "${SERVER_ADDR[$name]:-}" ]; then
        ui_error "There's already a server named $name."
        exit 1
    fi

    echo "Checking the other servers' copies of the server list..."
    check_registry_current || exit 1

    local probe k a b their_mode=single their_this=- their_serial=0 rt_status=unknown rt=-
    registry_set_server "$name" "$addr" "$user" "$repo" || exit 1

    [ "$yes" = true ] || link_server "$name" || true

    echo "Checking $name ($user@$addr)..."
    if probe=$(server_ssh "$name" "cd $repo && ./scripts/servers.sh --probe" </dev/null 2>/dev/null); then
        while read -r k a b; do
            case "$k" in
                serial) their_serial="$a" ;;
                mode) their_mode="$a" ;;
                this) their_this="$a" ;;
                runtime) rt_status="$a" rt="$b" ;;
            esac
        done <<< "$probe"
        if [ "$their_mode" = multi ] && [ "$their_this" != - ] && [ "$their_this" != "$name" ]; then
            ui_error "$addr is already server '$their_this' in a server list (serial $their_serial)."
            echo "    Remove it from that list first, or choose Set up multi-server mode → Leave multi-server mode on it."
            exit 1
        fi
        echo -e "  ${GREEN}✓${NC} SSH and repo"
        if [ "$rt_status" = ok ]; then
            echo -e "  ${GREEN}✓${NC} Runtime: $rt"
        else
            echo -e "  ${YELLOW}!${NC} Runtime: $rt ($rt_status). Set it up there before installing stacks."
        fi
    elif [ "$force" = true ]; then
        echo -e "  ${YELLOW}!${NC} No answer. Added anyway (--force): once it can be reached, run ./scripts/sync-servers.sh here."
    else
        ui_error "No answer from $user@$addr with an up-to-date repo at $repo."
        echo "    It needs key-based SSH from this server (ssh-copy-id $user@$addr) and"
        echo "    the repo cloned there with a current git pull. --force adds it anyway."
        exit 1
    fi

    echo
    echo "  Add $name ($addr, $user@…:$repo) to the server list on every server."
    if [ "$yes" != true ] && ! ui_confirm "Add it?"; then
        cancelled
    fi
    save_and_push
    echo
    echo "  Next: place stacks on $name (Set up multi-server mode), then install them there."
    [ ${#SERVER_NAMES[@]} -le 2 ] || \
        echo "  Also run Join on $name, to set up its SSH keys with the other servers."
}

# --- remove ---

cmd_remove() {
    local name="" unplace="" yes=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --unplace) unplace=--unplace; shift ;;
            --yes) yes=true; shift ;;
            -*) usage >&2; exit 1 ;;
            *) [ -z "$name" ] || { usage >&2; exit 1; }; name="$1"; shift ;;
        esac
    done
    require_multi

    if [ -z "$name" ]; then
        [ -t 0 ] || { usage >&2; exit 1; }
        local -a others=() labels=()
        local n choice i
        for n in "${SERVER_NAMES[@]}"; do
            [ "$n" = "$THIS_SERVER" ] && continue
            others+=("$n"); labels+=("$n (${SERVER_ADDR[$n]}) — $(stacks_on_server "$n" | sed 's/^$/no stacks/')")
        done
        [ ${#others[@]} -gt 0 ] || { ui_error "No other servers to remove."; exit 1; }
        choice=$(ui_choose "Remove which server?" "${labels[@]}") || cancelled
        for i in "${!labels[@]}"; do [ "${labels[$i]}" = "$choice" ] && name="${others[$i]}"; done
    fi

    if [ -z "${SERVER_ADDR[$name]:-}" ]; then
        ui_error "No server named $name."
        exit 1
    fi
    if [ "$name" = "$THIS_SERVER" ]; then
        ui_error "$name is this server."
        echo "    Remove it from another server, or choose Set up multi-server mode → Leave multi-server mode here."
        exit 1
    fi

    local placed
    placed=$(stacks_on_server "$name")
    if [ -n "$placed" ] && [ -z "$unplace" ]; then
        if [ -t 0 ] && [ "$yes" != true ]; then
            ui_warning "$name still has stacks placed on it: $placed"
            echo "    Move them with \"Migrate a stack\" on $name first. If $name is gone for good,"
            echo "    they can be taken off the list instead: their data stays on $name, untouched."
            ui_confirm "Take them off the list and remove $name?" || cancelled
            unplace=--unplace
        else
            ui_error "$name still has stacks placed on it: $placed"
            echo "    Move them with \"Migrate a stack\" on $name first, or use --unplace if $name"
            echo "    is gone for good (they come off the list; their data stays on $name)."
            exit 1
        fi
    fi

    echo "Checking the other servers' copies of the server list..."
    check_registry_current || exit 1

    echo
    echo "  Remove $name (${SERVER_ADDR[$name]}) from the server list on every other server."
    [ -z "$placed" ] || echo "  Stacks taken off the list (not placed anywhere afterwards): $placed"
    if [ "$yes" != true ] && ! ui_confirm "Remove it?"; then
        cancelled
    fi

    registry_remove_server "$name" "$unplace" || exit 1
    save_and_push
    echo
    echo "  $name keeps its old copy of the list; the others refuse it, since it's older."
    echo "  If $name is still in use, choose Set up multi-server mode → Leave multi-server mode on it."
}

# --- Main ---

cmd="${1:-}"
[ $# -eq 0 ] || shift
case "$cmd" in
    -h|--help) usage ;;
    --probe) server_probe ;;
    list) cmd_list ;;
    status) ui_header "AI-LAB — Server status"; cmd_status ;;
    add) ui_header "AI-LAB — Add a server"; cmd_add "$@" ;;
    remove) ui_header "AI-LAB — Remove a server"; cmd_remove "$@" ;;
    fix) ui_header "AI-LAB — Correct the server list"; cmd_fix "$@" ;;
    "")
        ui_header "AI-LAB — Servers"
        cmd_list
        [ -t 0 ] || exit 0
        OPT_STATUS="Check every server (runtime, stacks, server list)"
        OPT_FIX="Correct the server list to match what is installed"
        OPT_ADD="Add a server"
        OPT_REMOVE="Remove a server"
        choice=$(ui_choose "What next?" "$OPT_STATUS" "$OPT_FIX" "$OPT_ADD" "$OPT_REMOVE") || exit 0
        echo
        case "$choice" in
            "$OPT_STATUS") cmd_status ;;
            "$OPT_FIX") cmd_fix ;;
            "$OPT_ADD") cmd_add ;;
            "$OPT_REMOVE") cmd_remove ;;
        esac ;;
    *) usage >&2; exit 1 ;;
esac
