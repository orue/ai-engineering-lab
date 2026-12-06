#!/usr/bin/env bats
# The backup settings (kept in .env), the schedule they drive and the status a
# run leaves behind: library functions and backup-schedule.sh. backup.sh and
# restore.sh themselves are in backup-restore.bats.
#
# Single-quoted code runs later, in lib's shell or a stub (SC2016); $picks is
# split on purpose (SC2086).
# shellcheck disable=SC2016,SC2030,SC2031,SC2086

load ../helpers

setup() { sandbox_setup; }

units() { echo "$HOME/.config/systemd/user"; }
status_file() { echo "$HOME/.local/state/ai-engineering-lab/backup-status"; }

# ── Reading ───────────────────────────────────────────────────

@test "settings: every option has a default" {
    run lib 'for k in MAX_BACKUPS BACKUP_STACKS BACKUP_STATE BACKUP_PG_DUMP BACKUP_DAYS BACKUP_TIMES BACKUP_REMOTE; do
        printf "%s=[%s]\n" "$k" "$(backup_setting $k)"; done'
    assert_success
    assert_output "MAX_BACKUPS=[7]
BACKUP_STACKS=[]
BACKUP_STATE=[yes]
BACKUP_PG_DUMP=[yes]
BACKUP_DAYS=[daily]
BACKUP_TIMES=[03:00]
BACKUP_REMOTE=[]"
}

@test "settings: the environment beats .env, which beats the default" {
    write_env 'MAX_BACKUPS=3' 'BACKUP_TIMES=04:30'
    run lib 'echo "$(backup_setting MAX_BACKUPS) $(backup_setting BACKUP_TIMES)"'
    assert_output "3 04:30"
    MAX_BACKUPS=9 run lib 'backup_setting MAX_BACKUPS'
    assert_output "9"
}

# ── Writing ───────────────────────────────────────────────────

@test "settings: backup_set writes .env, creating it with mode 600" {
    run lib 'backup_set MAX_BACKUPS 14'
    assert_success
    assert_file_contains "$(env_file)" "MAX_BACKUPS=14"
    assert_equal "$(stat -c %a "$(env_file)")" "600"
}

@test "settings: backup_set replaces a value and keeps the other lines" {
    write_env 'POSTGRES_PASSWORD=secret' 'MAX_BACKUPS=3'
    run lib 'backup_set MAX_BACKUPS 5'
    assert_success
    assert_equal "$(cat "$(env_file)")" "POSTGRES_PASSWORD=secret
MAX_BACKUPS=5"
}

@test "settings: an empty value removes the key and brings the default back" {
    write_env 'BACKUP_REMOTE=a@b:/c' 'MAX_BACKUPS=3'
    run lib 'backup_set BACKUP_REMOTE ""; backup_setting BACKUP_REMOTE'
    assert_success
    assert_output ""
    assert_equal "$(cat "$(env_file)")" "MAX_BACKUPS=3"
}

@test "settings: bad values are refused with a reason and .env stays as it was" {
    write_env 'MAX_BACKUPS=3'
    local pair key val
    for pair in 'MAX_BACKUPS|0' 'MAX_BACKUPS|many' 'BACKUP_STATE|maybe' 'BACKUP_DAYS|Monday' \
        'BACKUP_DAYS|daily,Mon' 'BACKUP_TIMES|25:00' 'BACKUP_TIMES|3:00' 'BACKUP_TIMES|03:00;rm' \
        'BACKUP_TIMES|01:00,02:00,03:00,04:00,05:00,06:00,07:00' 'BACKUP_STACKS|nope' \
        'BACKUP_REMOTE|host:/path' 'BACKUP_REMOTE|u@h:relative' 'BACKUP_REMOTE|u@h:/a b' \
        'BACKUP_REMOTE|-o@h:/p' 'BACKUP_REMOTE|u@h:/p;reboot' 'BACKUP_DEST|relative/dir' \
        'BACKUP_DEST|/mnt/a:b' 'BACKUP_DEST|/mnt/$HOME'; do
        key="${pair%%|*}" val="${pair#*|}"
        run lib 'backup_set "$1" "$2"' "$key" "$val"
        assert_failure 1
        [ -n "$output" ] || _fail "no reason given for $key=$val"
    done
    assert_equal "$(cat "$(env_file)")" "MAX_BACKUPS=3"
}

@test "settings: good values are accepted" {
    local pair key val
    for pair in 'MAX_BACKUPS|30' 'BACKUP_STATE|no' 'BACKUP_PG_DUMP|yes' 'BACKUP_DAYS|daily' \
        'BACKUP_DAYS|Mon,Wed,Fri' 'BACKUP_TIMES|03:00' 'BACKUP_TIMES|00:15,12:00,23:59' \
        'BACKUP_STACKS|postgresql,monitoring' 'BACKUP_REMOTE|backup@nas.lan:/srv/backups' \
        'BACKUP_DEST|/mnt/backup' 'BACKUP_DEST|~/backups'; do
        key="${pair%%|*}" val="${pair#*|}"
        run lib 'backup_set "$1" "$2"' "$key" "$val"
        assert_success
    done
}

# ── The schedule ──────────────────────────────────────────────

@test "schedule: daily at 03:00 by default" {
    run lib 'backup_oncalendar'
    assert_output "*-*-* 03:00:00"
}

@test "schedule: chosen days and several times make one line per time" {
    write_env 'BACKUP_DAYS=Mon,Thu' 'BACKUP_TIMES=02:30,14:00'
    run lib 'backup_oncalendar'
    assert_output "Mon,Thu *-*-* 02:30:00
Mon,Thu *-*-* 14:00:00"
}

@test "schedule: enable writes the units and starts the timer" {
    stub systemctl
    write_env 'BACKUP_TIMES=01:15,13:45' 'BACKUP_DAYS=Sat,Sun'
    run run_script backup-schedule.sh enable
    assert_success
    assert_output_contains "Scheduled backups are on"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=Sat,Sun *-*-* 01:15:00"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=Sat,Sun *-*-* 13:45:00"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "Persistent=true"
    assert_file_contains "$(units)/ai-engineering-lab-backup.service" "ExecStart=\"$REPO_ROOT/scripts/backup.sh\" --scheduled"
    assert_called "systemctl --user enable --now ai-engineering-lab-backup.timer"
}

@test "schedule: apply rewrites the timer after a change, and does nothing while it is off" {
    stub systemctl
    run run_script backup-schedule.sh apply
    assert_success
    [ ! -e "$(units)/ai-engineering-lab-backup.timer" ]
    refute_called "systemctl --user restart"

    run run_script backup-schedule.sh enable
    write_env 'BACKUP_TIMES=05:00'
    run run_script backup-schedule.sh apply
    assert_success
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=*-*-* 05:00:00"
    assert_called "systemctl --user restart ai-engineering-lab-backup.timer"
}

@test "schedule: a schedule systemd can't read is refused and the old timer stays" {
    stub systemctl
    run run_script backup-schedule.sh enable
    assert_success
    stub systemd-analyze 'exit 1'
    write_env 'BACKUP_TIMES=05:00'
    run run_script backup-schedule.sh apply
    assert_failure 1
    assert_output_contains "can't read the schedule"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=*-*-* 03:00:00"
}

@test "schedule: disable stops the timer and removes the units" {
    stub systemctl
    run run_script backup-schedule.sh enable
    run run_script backup-schedule.sh disable
    assert_success
    assert_called "systemctl --user disable --now ai-engineering-lab-backup.timer"
    [ ! -e "$(units)/ai-engineering-lab-backup.timer" ]
    [ ! -e "$(units)/ai-engineering-lab-backup.service" ]
}

@test "schedule: status says when it is off, and shows the last result" {
    stub systemctl
    run run_script backup-schedule.sh status
    assert_success
    assert_output_contains "Scheduled backups are off"
    lib 'backup_status_set result failed; backup_status_set last_ok 1700000000; backup_status_set remote failed; backup_status_set note "off-site copy failed"'
    run run_script backup-schedule.sh status
    assert_output_contains "Last run:         failed"
    assert_output_contains "Off-site copy:    failed"
    assert_output_contains "Note:             off-site copy failed"
}

@test "schedule: an unknown action changes nothing" {
    stub systemctl
    run run_script backup-schedule.sh nonsense
    assert_failure 1
    [ ! -e "$(units)" ]
}

# ── The header's view of the last run ─────────────────────────

@test "last run: nothing is shown before a run" {
    run lib 'backup_last_summary'
    assert_success
    assert_output ""
}

@test "last run: a good one shows its age, a failed one is a warning" {
    run lib 'backup_status_set result ok; backup_status_set last_ok $(( $(date +%s) - 7300 )); backup_last_summary'
    assert_output "ok|backup 2h ago"
    run lib 'backup_status_set result failed; backup_last_summary'
    assert_output "warn|last backup failed"
}

@test "last run: no good backup for 3 days is a warning once the timer is on" {
    run lib 'backup_status_set result ok; backup_status_set last_ok $(( $(date +%s) - 4*86400 )); backup_last_summary'
    assert_output "ok|backup 4d ago"
    mkdir -p "$(units)"; : > "$(units)/ai-engineering-lab-backup.timer"
    run lib 'backup_last_summary'
    assert_output "warn|last backup 4d ago"
}

# ── The menu ──────────────────────────────────────────────────
# backup_settings_menu with its answers queued: picks are the 0-based index of
# each list entry (b goes back) and inputs are what the text prompts get.
#   Main list: 0 now, 1 destination, 2 keep, 3 stacks, 4 state, 5 pg dump,
#   6 schedule on/off, 7 days, 8 times, 9 off-site, 10 last result.
#   Off-site list: 0 destination, 1 SSH access, 2 test, 3 send now, 4 off.

menu() {  # menu "<picks>" [input]...
    local picks="$1"; shift
    export PICKQ="$BATS_TEST_TMPDIR/picks" INPQ="$BATS_TEST_TMPDIR/inputs"
    printf '%s\n' $picks > "$PICKQ"
    printf '%s\n' "$@" > "$INPQ"
    local defs
    defs=$(fns ai-engineering-lab.sh backup_show_settings backup_edit_value backup_toggle \
        backup_apply_schedule backup_pick_days backup_pick_stacks backup_remote_menu backup_settings_menu)
    run lib "$defs"'
SCRIPT_DIR="$REPO_ROOT/scripts"
PICK=-1 WENT_BACK=false
pick() {
    local a; a=$(head -n 1 "$PICKQ"); sed -i 1d "$PICKQ"
    if [ -z "$a" ] || [ "$a" = b ]; then WENT_BACK=true; return 1; fi
    PICK=$a
}
ui_input() { head -n 1 "$INPQ"; sed -i 1d "$INPQ"; }
run_step() { "$@" || true; }
ui_pause() { :; }
backup_settings_menu'
}

@test "menu: it shows what a backup is set to" {
    write_env 'BACKUP_REMOTE=backup@nas.lan:/srv/b' 'MAX_BACKUPS=5'
    menu "b"
    assert_success
    assert_output_contains "Backup settings"
    assert_output_contains "/mnt/backup"
    assert_output_contains "the newest 5"
    assert_output_contains "backup@nas.lan:/srv/b"
    assert_output_contains "off"
}

@test "menu: destination and keep are saved to .env" {
    # shellcheck disable=SC2088  # the menu is given a literal ~/
    menu "1 2 b" "~/saved" "14"
    assert_success
    assert_file_contains "$(env_file)" "BACKUP_DEST=~/saved"
    assert_file_contains "$(env_file)" "MAX_BACKUPS=14"
}

@test "menu: a bad value is explained and not saved" {
    menu "1 2 8 b" "relative" "0" "25:00"
    assert_success
    assert_output_contains "Use a full path"
    assert_output_contains "Use a whole number"
    assert_output_contains "Use 24-hour times"
    [ ! -e "$(env_file)" ] || ! grep -q 'BACKUP_' "$(env_file)"
}

@test "menu: an unchanged value says so" {
    menu "2 b" "7"
    assert_output_contains "Unchanged"
}

@test "menu: settings and state, and the PostgreSQL dump, switch between yes and no" {
    menu "4 5 b"
    assert_success
    assert_file_contains "$(env_file)" "BACKUP_STATE=no"
    assert_file_contains "$(env_file)" "BACKUP_PG_DUMP=no"
    menu "4 b"
    assert_file_contains "$(env_file)" "BACKUP_STATE=yes"
}

@test "menu: stacks take a list, or all to go back to every stack" {
    menu "3 b" "postgresql,monitoring"
    assert_file_contains "$(env_file)" "BACKUP_STACKS=postgresql,monitoring"
    menu "3 b" "all"
    [ -z "$(grep BACKUP_STACKS "$(env_file)" || true)" ]
    menu "3 b" "nonsense"
    assert_output_contains "Unknown stack: nonsense"
}

@test "menu: schedule on installs the timer, and again turns it off" {
    stub systemctl
    menu "6 b"
    assert_success
    [ -f "$(units)/ai-engineering-lab-backup.timer" ]
    menu "6 b"
    assert_output_contains "on — daily at 03:00"
    [ ! -e "$(units)/ai-engineering-lab-backup.timer" ]
}

@test "menu: times change the saved schedule and, when it is on, the running timer" {
    stub systemctl
    menu "6 8 b" "01:30,13:00"
    assert_success
    assert_file_contains "$(env_file)" "BACKUP_TIMES=01:30,13:00"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=*-*-* 01:30:00"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=*-*-* 13:00:00"
    assert_called "systemctl --user restart ai-engineering-lab-backup.timer"
}

@test "menu: changing the times while the schedule is off only saves them" {
    stub systemctl
    menu "8 b" "05:00"
    assert_file_contains "$(env_file)" "BACKUP_TIMES=05:00"
    [ ! -e "$(units)/ai-engineering-lab-backup.timer" ]
    refute_called "systemctl"
}

@test "menu: days — every day, weekdays, weekends or chosen" {
    menu "7 1 b"
    assert_file_contains "$(env_file)" "BACKUP_DAYS=Mon,Tue,Wed,Thu,Fri"
    menu "7 2 b"
    assert_file_contains "$(env_file)" "BACKUP_DAYS=Sat,Sun"
    menu "7 3 b" "Mon,Thu"
    assert_file_contains "$(env_file)" "BACKUP_DAYS=Mon,Thu"
    menu "7 0 b"
    assert_file_contains "$(env_file)" "BACKUP_DAYS=daily"
    menu "7 3 b" "Funday"
    assert_output_contains "Use daily, or days like Mon,Wed,Fri."
    assert_file_contains "$(env_file)" "BACKUP_DAYS=daily"
}

@test "menu: new days reach the running timer" {
    stub systemctl
    menu "6 7 2 b"
    assert_file_contains "$(units)/ai-engineering-lab-backup.timer" "OnCalendar=Sat,Sun *-*-* 03:00:00"
}

@test "menu: the off-site destination, test and removal" {
    stub rsync
    stub ssh
    menu "9 0 2 b b" "backup@nas.lan:/srv/b"
    assert_success
    assert_file_contains "$(env_file)" "BACKUP_REMOTE=backup@nas.lan:/srv/b"
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=15 backup@nas.lan"
    menu "9 4 b b"
    [ -z "$(grep BACKUP_REMOTE "$(env_file)" || true)" ]
    assert_output_contains "The off-site copy is off"
}

@test "menu: SSH access needs a destination first" {
    menu "9 1 b b"
    assert_output_contains "Set the destination first"
}

@test "menu: a bad off-site destination is refused" {
    menu "9 0 b b" "backup@nas.lan:srv"
    assert_output_contains "Use user@host:/absolute/path"
    [ ! -e "$(env_file)" ] || ! grep -q BACKUP_REMOTE "$(env_file)"
}
