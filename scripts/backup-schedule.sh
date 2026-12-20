#!/usr/bin/env bash
# backup-schedule.sh — Run backup.sh on a schedule with a systemd user timer
#
# Usage: ./scripts/backup-schedule.sh [status|enable|disable|apply]
#   status   Show whether the timer is on, when it runs next and the last result (default)
#   enable   Install and start the timer
#   disable  Stop the timer and remove its units
#   apply    Rewrite the timer from the current settings (after changing the days
#            or times); does nothing while the timer is off
# Settings (in .env): BACKUP_DAYS (daily, or Mon,Wed,...) and BACKUP_TIMES (HH:MM,
# comma-separated). The timer runs `backup.sh --scheduled` as this user, catches
# up after a missed run (Persistent=) and waits up to 5 minutes at random.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ACTION="${1:-status}"
SERVICE_FILE="$BACKUP_UNIT_DIR/$BACKUP_UNIT.service"
TIMER_FILE="$BACKUP_UNIT_DIR/$BACKUP_UNIT.timer"

case "$ACTION" in
    status|enable|disable|apply) ;;
    -h|--help) sed -n '2,/^set /{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown action: $ACTION"; exit 1 ;;
esac

# A conf that still records Podman: stop before the timer changes (status and disable stay open).
case "$ACTION" in enable|apply) refuse_podman_record ;; esac

ui_header "AI-LAB — Backup schedule"

if ! command -v systemctl &>/dev/null; then
    ui_error "systemctl not found — scheduled backups need systemd."
    exit 1
fi

# ExecStart= treats % as a specifier and splits on spaces unless quoted.
unit_path() {
    local p="$1"
    p="${p//%/%%}"
    printf '"%s"' "$p"
}

write_units() {
    local expr line
    mkdir -p "$BACKUP_UNIT_DIR"

    {
        echo "[Unit]"
        echo "Description=AI-LAB scheduled backup"
        echo
        echo "[Service]"
        echo "Type=oneshot"
        echo "ExecStart=$(unit_path "$SCRIPT_DIR/backup.sh") --scheduled"
        echo "Nice=10"
        echo "IOSchedulingClass=idle"
    } > "$SERVICE_FILE.tmp"

    {
        echo "[Unit]"
        echo "Description=AI-LAB scheduled backup"
        echo
        echo "[Timer]"
        while IFS= read -r line; do
            echo "OnCalendar=$line"
        done < <(backup_oncalendar)
        echo "Persistent=true"
        echo "RandomizedDelaySec=300"
        echo
        echo "[Install]"
        echo "WantedBy=timers.target"
    } > "$TIMER_FILE.tmp"

    # Refuse a schedule systemd can't read, before it replaces a working one.
    if command -v systemd-analyze &>/dev/null; then
        while IFS= read -r expr; do
            if ! systemd-analyze calendar "$expr" &>/dev/null; then
                rm -f "$SERVICE_FILE.tmp" "$TIMER_FILE.tmp"
                ui_error "systemd can't read the schedule \"$expr\"."
                return 1
            fi
        done < <(backup_oncalendar)
    fi

    mv "$SERVICE_FILE.tmp" "$SERVICE_FILE"
    mv "$TIMER_FILE.tmp" "$TIMER_FILE"
}

show_schedule() {
    local line
    echo -e "  ${DIM}Runs:${NC}"
    while IFS= read -r line; do
        echo "    $line"
    done < <(backup_oncalendar)
}

warn_if_no_linger() {
    local linger
    linger=$(loginctl show-user "$USER" -p Linger --value 2>/dev/null || true)
    if [ "$linger" != yes ]; then
        ui_warning "Lingering is off, so the timer only runs while you're logged in."
        echo "    Run: sudo loginctl enable-linger $USER"
    fi
}

do_enable() {
    write_units || exit 1
    systemctl --user daemon-reload
    systemctl --user enable --now "$BACKUP_UNIT.timer"
    ui_success "Scheduled backups are on"
    show_schedule
    warn_if_no_linger
    if [ -z "$(backup_setting BACKUP_REMOTE)" ]; then
        echo -e "  ${DIM}Backups stay on this server. Set an off-site copy to survive losing it.${NC}"
    fi
}

do_disable() {
    if backup_schedule_installed; then
        systemctl --user disable --now "$BACKUP_UNIT.timer" 2>/dev/null || true
        rm -f "$TIMER_FILE" "$SERVICE_FILE"
        systemctl --user daemon-reload
    fi
    ui_success "Scheduled backups are off"
}

do_apply() {
    if ! backup_schedule_installed; then
        echo -e "  ${DIM}The schedule is off, so there is nothing to update.${NC}"
        return 0
    fi
    write_units || exit 1
    systemctl --user daemon-reload
    systemctl --user restart "$BACKUP_UNIT.timer"
    ui_success "Schedule updated"
    show_schedule
}

do_status() {
    if backup_schedule_installed; then
        ui_success "Scheduled backups are on"
        show_schedule
        systemctl --user list-timers "$BACKUP_UNIT.timer" --no-pager 2>/dev/null | sed -n '1,2p' | sed 's/^/    /' || true
    else
        echo -e "  ${DIM}Scheduled backups are off.${NC}"
    fi
    local result last_ok remote note
    if result=$(backup_status_get result); then
        echo
        last_ok=$(backup_status_get last_ok) || last_ok=""
        if [[ "$last_ok" =~ ^[0-9]+$ ]]; then
            echo "  Last good backup: $(date -d "@$last_ok" '+%Y-%m-%d %H:%M' 2>/dev/null || echo "$last_ok")"
        else
            echo "  Last good backup: none yet"
        fi
        echo "  Last run:         $result"
        remote=$(backup_status_get remote) || remote=off
        echo "  Off-site copy:    $remote"
        note=$(backup_status_get note) || note=""
        [ -z "$note" ] || echo "  Note:             $note"
    fi
}

case "$ACTION" in
    enable) do_enable ;;
    disable) do_disable ;;
    apply) do_apply ;;
    status) do_status ;;
esac
