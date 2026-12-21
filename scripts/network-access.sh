#!/usr/bin/env bash
# network-access.sh — Choose which address the stacks' ports are published on.
#
# Usage: ./scripts/network-access.sh [status|set <address>]
#   (no option)    Show the setting and choose another
#   status         Only show it
#   set <address>  127.0.0.1, one of this server's addresses, or 0.0.0.0 (all)
#
# Changing it re-runs the installers of this server's stacks, which restarts
# them.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

action="${1:-choose}"
case "$action" in
    choose | status | set) ;;
    -h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $action (try --help)" >&2; exit 2 ;;
esac

load_config 2>/dev/null || true
# A conf that still records Podman: stop before anything changes (status stays open).
[ "$action" = status ] || refuse_podman_record
ensure_server_profile || { ui_error "Couldn't scan this server."; exit 1; }

describe() {
    case "$1" in
        "") echo "every interface (not chosen yet)" ;;
        0.0.0.0) echo "every interface" ;;
        127.0.0.1) echo "this server only (127.0.0.1)" ;;
        *) echo "$1 only" ;;
    esac
}

ui_header "Network access"
echo "  Published on: $(describe "$(publish_address)")"
echo "  This server:  $([ "$(server_exposure)" = public ] && echo "may be reachable from the internet" || echo "on a private network")"
echo
if [ "$action" = status ]; then
    access_hint
    exit 0
fi

if [ "$action" = set ]; then
    new="${2:-}"
else
    values=(127.0.0.1)
    labels=("This server only (reach it through an SSH tunnel)")
    for ip in $(private_addresses); do
        values+=("$ip")
        labels+=("$ip only (private network or Tailscale)")
    done
    values+=(0.0.0.0)
    labels+=("Every interface")
    choice=$(ui_choose "Publish the stacks' ports on:" "${labels[@]}") || { echo "  Cancelled."; exit 0; }
    new=""
    for i in "${!labels[@]}"; do
        [ "${labels[$i]}" != "$choice" ] || new="${values[$i]}"
    done
    [ -n "$new" ] || { echo "  Cancelled."; exit 0; }
fi

case "$new" in
    127.0.0.1 | 0.0.0.0) ;;
    *)
        known=" $(private_addresses | tr '\n' ' ') $(server_profile_get public_ipv4 | tr ',' ' ') "
        if ! _ipv4_valid "$new" || [[ "$known" != *" $new "* ]]; then
            ui_error "'$new' isn't an address of this server."
            exit 1
        fi ;;
esac

if [ "$new" = 127.0.0.1 ] && [ "${DEPLOYMENT_MODE:-single}" = multi ]; then
    ui_warning "The other servers won't be able to reach stacks here."
    [ "$action" = set ] || ui_confirm "Continue?" || { echo "  Cancelled."; exit 0; }
fi
if [ "$new" = 0.0.0.0 ] && [ "$(server_exposure)" = public ]; then
    ui_warning "Anyone who can reach this server can reach the ports; the dashboard has no login."
    [ "$action" = set ] || ui_confirm "Publish on every interface anyway?" || { echo "  Cancelled."; exit 0; }
fi

set_config_value PUBLISH_ADDRESS "$new"
ui_success "Ports will be published on: $(describe "$new")"

# Installed stacks, each after what it connects to.
installed=()
if runtime_chosen; then
    refresh_states
    if [ "$STATES_KNOWN" != true ]; then
        ui_error "Can't tell what is installed: $STATES_REASON. Run the installers again once it works."
        exit 1
    fi
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(tr ',' ' ' <<< "${STACK_SERVICES[$stack]}"); do
            if [ -n "${SVC_STATE[$svc]:-}" ]; then installed+=("$stack"); break; fi
        done
    done
fi
if [ ${#installed[@]} -eq 0 ]; then
    echo "  It applies to the stacks you install from now on."
    exit 0
fi

echo
echo "  To apply it, these stacks are installed again, which restarts them: ${installed[*]}"
if [ "$action" != set ] && ! ui_confirm "Apply now?" Yes; then
    echo "  Not applied. Run each stack's installer when it suits you."
    exit 0
fi
mapfile -t ordered < <(stack_deps_resolved "${installed[@]}")
failed=()
for stack in "${ordered[@]}"; do
    [[ " ${installed[*]} " == *" $stack "* ]] || continue
    "$SCRIPT_DIR/${STACK_SCRIPTS[$stack]}" || failed+=("$stack")
done
echo
if [ ${#failed[@]} -gt 0 ]; then
    ui_error "Not applied to: ${failed[*]}. Fix the errors above and run those installers again."
    exit 1
fi
ui_success "Applied."
access_hint
