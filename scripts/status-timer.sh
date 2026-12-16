#!/usr/bin/env bash
# status-timer.sh — Keep the dashboard's status fresh with a systemd user timer
#
# Usage: ./scripts/status-timer.sh [status|enable|disable|run]
#   status   Show whether the timer is on (default)
#   enable   Install and start it (every minute)
#   disable  Stop it and remove its units
#   run      What the timer does: write status.json here, or send this server's
#            status to the server the dashboard is on. Turns the timer off when
#            there is no dashboard any more.
# The installers turn it on; there is nothing to configure.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034  # read by the library
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034
QUADLET_DIR="$HOME/.config/containers/systemd"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

case "${1:-status}" in
    -h|--help) sed -n '2,/^set /{/^#/p;}' "$0" | sed 's/^# \{0,1\}//' ;;
    run)
        # A runtime switch takes the dashboard down and puts it back.
        # So does a runtime that can't be asked: nothing would look installed.
        if switch_pending || [ "$(runtime_status)" != ok ]; then exit 0; fi
        if status_timer_wanted; then
            write_dashboard_status
        else
            status_timer_disable
        fi ;;
    enable)
        status_timer_enable || { ui_error "Couldn't turn on the status timer"; exit 1; }
        ui_success "The status timer is on" ;;
    disable)
        status_timer_disable
        ui_success "The status timer is off" ;;
    status)
        if status_timer_installed; then
            ui_success "The status timer is on"
            systemctl --user list-timers "$STATUS_UNIT.timer" --no-pager 2>/dev/null | sed -n '1,2p' || true
        else
            echo "  The status timer is off."
        fi ;;
    *) echo "Unknown action: $1" >&2; exit 1 ;;
esac
