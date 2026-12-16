#!/usr/bin/env bash
# sync-servers.sh — Keep the server registry the same on every server.
#
# The registry (~/.config/ai-engineering-lab/servers) lists the servers and
# which stack runs where. setup-servers.sh and migrate.sh copy it to the other
# servers after changing it; run this when a server couldn't be reached then,
# or to see whether they all have the same one.
#
# Usage: ./scripts/sync-servers.sh [--check | --force [--yes]]
#   (no option)       Copy this server's registry to every other server
#   --check           Show each server's registry serial; changes nothing
#                     (exit 1 when one differs or can't be reached)
#   --force           Make this server's registry the one on every server, over
#                     a newer or conflicting copy elsewhere (changes made only
#                     there are lost); asks first unless --yes
#   --print           Print this server's registry (used over SSH)
#   --receive <name>  Take the registry on stdin as server <name> (used over
#                     SSH by the other servers; refuses an older or conflicting one)
#   --receive-status <name>
#                     Take server <name>'s status report on stdin into the
#                     dashboard here (used over SSH by the other servers)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034  # read by the library's install helpers
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

usage() { sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; }

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    --print)
        if [ ! -f "$AI_ENGINEERING_LAB_SERVERS" ]; then
            echo "No server registry on this server." >&2
            exit 1
        fi
        cat "$AI_ENGINEERING_LAB_SERVERS"
        exit 0 ;;
    --receive-status)
        name="${2:-}"
        if ! registry_field_ok name "$name"; then
            echo "Usage: $0 --receive-status <server name>" >&2
            exit 1
        fi
        receive_dashboard_status "$name"
        exit $? ;;
    --receive)
        name="${2:-}"
        if ! registry_field_ok name "$name"; then
            echo "Usage: $0 --receive <server name>" >&2
            exit 1
        fi
        tmp=$(mktemp)
        trap 'rm -f "$tmp"' EXIT
        cat > "$tmp"
        rc=0
        receive_registry "$tmp" "$name" || rc=$?
        exit "$rc" ;;
    --check|--force|"") ;;
    *) usage >&2; exit 1 ;;
esac

mode="${1:-push}"

load_config 2>/dev/null || true
if [ "${DEPLOYMENT_MODE:-single}" != multi ]; then
    echo "This server isn't set up for multi-server; nothing to sync."
    exit 0
fi
if [ "$REGISTRY_SOURCE" != file ]; then
    if [ -n "$REGISTRY_ERROR" ]; then
        ui_error "The server registry can't be read: $REGISTRY_ERROR"
    else
        ui_error "No server registry yet (older layout in .ai-engineering-lab.conf)."
        echo "    Run ./scripts/setup-servers.sh once to create it."
    fi
    exit 1
fi
if ! this_server_listed; then
    ui_error "This server (${THIS_SERVER:-not set}) isn't in the registry."
    echo "    Run ./scripts/setup-servers.sh and join from a server that has it."
    exit 1
fi

if [ "$mode" = --check ]; then
    ui_header "AI-LAB — Server registry"
    echo "  This server: $THIS_SERVER (serial $REGISTRY_SERIAL)"
    echo
    rc=0
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" = "$THIS_SERVER" ] && continue
        if ! server_ssh "$name" "cd ${SERVER_REPO[$name]} && ./scripts/sync-servers.sh --print" \
                > "$tmp" 2>/dev/null </dev/null; then
            echo -e "  ${RED}✗${NC} $name (${SERVER_ADDR[$name]}): can't be read"
            rc=1
        elif cmp -s "$tmp" "$AI_ENGINEERING_LAB_SERVERS"; then
            echo -e "  ${GREEN}✓${NC} $name: same"
        else
            their=$(parse_registry "$tmp" 2>/dev/null; echo "$REGISTRY_SERIAL")
            if [ "$their" = 0 ]; then
                echo -e "  ${RED}✗${NC} $name: unreadable registry"
            else
                echo -e "  ${YELLOW}!${NC} $name: serial $their, differs"
            fi
            rc=1
        fi
    done
    exit "$rc"
fi

if [ "$mode" = --force ]; then
    ui_header "AI-LAB — Make this server list the one everywhere"
    echo "  This server: $THIS_SERVER (serial $REGISTRY_SERIAL)"
    echo
    check_registry_current || true
    echo
    echo "  Every server's list becomes this one, as serial $((REGISTRY_HIGHEST_SERIAL + 1))."
    echo "  Changes made only on another server's copy are lost."
    if [ "${2:-}" != --yes ] && ! ui_confirm "Replace the list on every server with this one?"; then
        echo "  Cancelled."
        exit 0
    fi
    REGISTRY_SERIAL="$REGISTRY_HIGHEST_SERIAL"
    write_registry || { ui_error "Couldn't write $AI_ENGINEERING_LAB_SERVERS"; exit 1; }
    apply_registry_here
    echo
    push_registry
    exit $?
fi

ui_header "AI-LAB — Sync server registry"
echo "  Copying serial $REGISTRY_SERIAL from $THIS_SERVER to the other servers..."
echo
push_registry
