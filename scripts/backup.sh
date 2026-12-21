#!/usr/bin/env bash
# backup.sh — Archive stack volumes to $BACKUP_DEST/ai-engineering-lab/<timestamp>/
#
# Usage: ./scripts/backup.sh [--all | --scheduled | --test-remote | --push]
#   --all          Back up every stack without asking
#   --scheduled    What the timer runs: the stacks in BACKUP_STACKS (all when
#                  unset), no questions, one run at a time
#   --test-remote  Check that BACKUP_REMOTE can be reached and written to
#   --push         Copy the newest local backup to BACKUP_REMOTE now
# Settings, each from the environment, then .env, then the default (all of them
# can be changed in the menu: Backup settings & schedule):
#   BACKUP_DEST (/mnt/backup), MAX_BACKUPS (7), BACKUP_STACKS (all),
#   BACKUP_STATE (yes), BACKUP_PG_DUMP (yes), BACKUP_REMOTE (none),
#   BACKUP_DAYS and BACKUP_TIMES (the timer, see backup-schedule.sh).
# Env: TIMESTAMP (default now — lets a caller know the output dir)
#
# A backup folder holds <volume>.tar.gz per volume, state.tar.gz (.env, the
# server list, image pins and the settings file, mode 600) and
# postgresql.sql.gz (a SQL dump taken from the running database).
#
# Archives are written to a hidden .partial-* folder that is renamed to
# <timestamp> only when the whole run succeeds. A run that fails, or finds no
# volume to archive, saves nothing, removes no old backup and exits with an
# error. Afterwards the oldest backups beyond MAX_BACKUPS are removed: only
# folders named YYYYMMDD-HHMMSS that hold a backup, never this run's. With
# BACKUP_REMOTE set the new folder is then copied there over SSH (rsync) and the
# remote is trimmed to the same count; if that fails the local backup stays and
# the run exits with an error. Every run records its result for the menu header.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

ALL=false
SCHEDULED=false
ACTION=backup
while [ $# -gt 0 ]; do
    case "$1" in
        --all) ALL=true ;;
        --scheduled) SCHEDULED=true; ALL=true ;;
        --test-remote) ACTION=test-remote ;;
        --push) ACTION=push ;;
        -h|--help) sed -n '2,/^set /{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

BACKUP_DEST="$(backup_dest)"
BACKUP_DIR="$BACKUP_DEST/ai-engineering-lab"
TIMESTAMP="${TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
MAX_BACKUPS="$(backup_setting MAX_BACKUPS)"
FINAL_DIR="$BACKUP_DIR/$TIMESTAMP"
STAGING_DIR="$BACKUP_DIR/.partial-$TIMESTAMP.$$"
ARCHIVED=0
RUN_STARTED=false
LOCAL_OK=false
REMOTE_RESULT=off
NOTES=()

# Stack data (STACK_VOLUMES, STACK_NAMES, STACK_ORDER) defined in lib-ai-engineering-lab.sh

ui_header "AI-LAB — Backup"

# ── Off-site copy (rsync over SSH) ───────────────────────────

REMOTE="$(backup_setting BACKUP_REMOTE)"
REMOTE_HOST="${REMOTE%%:*}"
REMOTE_PATH="${REMOTE#*:}"
REMOTE_DIR="${REMOTE_PATH%/}/ai-engineering-lab"
SSH_CMD=(ssh -o BatchMode=yes -o ConnectTimeout=15)

require_remote() {
    if [ -z "$REMOTE" ]; then
        ui_error "No off-site copy is set. Set BACKUP_REMOTE=user@host:/path (menu: Backup settings & schedule)."
        return 1
    fi
    local msg
    if ! msg=$(backup_validate BACKUP_REMOTE "$REMOTE"); then
        ui_error "BACKUP_REMOTE=$REMOTE: $msg"
        return 1
    fi
    local tool
    for tool in rsync ssh; do
        if ! command -v "$tool" &>/dev/null; then
            ui_error "$tool isn't installed here. Run: sudo apt-get install -y rsync openssh-client"
            return 1
        fi
    done
}

# Can we log in without a password, and does the folder exist or can it be made?
test_remote() {
    require_remote || return 1
    echo -e "  ${DIM}Checking $REMOTE_HOST...${NC}"
    if ! "${SSH_CMD[@]}" "$REMOTE_HOST" "command -v rsync >/dev/null && mkdir -p '$REMOTE_DIR' && test -w '$REMOTE_DIR'"; then
        ui_error "Couldn't use $REMOTE."
        echo "    It needs key-based SSH (ssh-copy-id $REMOTE_HOST), rsync on that machine"
        echo "    and a folder this user can write to."
        return 1
    fi
    ui_success "$REMOTE_HOST:$REMOTE_DIR is reachable and writable"
}

# Copy <dir> to the remote, then remove its oldest backups beyond MAX_BACKUPS.
push_offsite() {
    local dir="$1" name keep excess old
    name="$(basename "$dir")"
    require_remote || return 1
    echo
    echo -e "  ${DIM}Copying $name to $REMOTE_HOST...${NC}"
    rsync -a --mkpath --partial -e "${SSH_CMD[*]}" -- "$dir" "$REMOTE_HOST:$REMOTE_DIR/" || return 1

    if ! [[ "$MAX_BACKUPS" =~ ^0*[1-9][0-9]{0,8}$ ]]; then
        ui_warning "MAX_BACKUPS=$MAX_BACKUPS isn't a whole number, 1 or more — the remote was not trimmed."
        return 0
    fi
    keep=$((10#$MAX_BACKUPS))
    local -a remote_backups
    mapfile -t remote_backups < <("${SSH_CMD[@]}" "$REMOTE_HOST" "ls -1 -- '$REMOTE_DIR'" | grep -E '^[0-9]{8}-[0-9]{6}$' | sort) || true
    excess=$((${#remote_backups[@]} - keep))
    for old in "${remote_backups[@]}"; do
        [ "$excess" -gt 0 ] || break
        [ "$old" != "$name" ] || continue
        echo "  Removing old off-site backup: $old"
        "${SSH_CMD[@]}" "$REMOTE_HOST" "rm -rf -- '$REMOTE_DIR/$old'" || return 1
        excess=$((excess - 1))
    done
    ui_success "Off-site copy: $REMOTE_HOST:$REMOTE_DIR/$name"
}

case "$ACTION" in
    test-remote)
        test_remote || exit 1
        exit 0 ;;
    push)
        [ -d "$BACKUP_DIR" ] || { ui_error "No backups in $BACKUP_DIR yet."; exit 1; }
        newest=$(find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d -name '[0-9]*-[0-9]*' | sort | tail -1)
        if [ -z "$newest" ] || ! backup_dir_has_data "$newest"; then
            ui_error "No backups in $BACKUP_DIR yet."
            exit 1
        fi
        push_offsite "$newest" || { ui_error "The off-site copy failed."; exit 1; }
        exit 0 ;;
esac

# Write what this run did for the menu header and `backup-schedule.sh status`.
record_result() {
    local rc="$1" result=ok
    [ "$rc" -eq 0 ] || result=failed
    backup_status_set last_run "$(date +%s)" || return 0
    backup_status_set result "$result"
    [ "$LOCAL_OK" = false ] || backup_status_set last_ok "$(date +%s)"
    backup_status_set remote "$REMOTE_RESULT"
    backup_status_set note "$(IFS='; '; echo "${NOTES[*]:-}")"
}

# EXIT trap: whatever is still in the staging folder belongs to a failed run.
# The result is kept for the menu header (a run that never started isn't one).
finish() {
    local rc=$?
    if [ -d "$STAGING_DIR" ]; then
        rm -rf "$STAGING_DIR"
        ui_error "Backup failed — nothing was saved, and no old backup was removed."
    fi
    if [ "$RUN_STARTED" = true ]; then
        record_result "$rc"
    fi
}

# A scheduled run's failure is always recorded, even one that stops before it
# starts (no runtime, no destination), so the menu header shows it. A run
# someone starts by hand records itself once it is under way.
if [ "$SCHEDULED" = true ]; then
    RUN_STARTED=true
    trap finish EXIT
fi

exit_if_no_runtime "back up"
# A timer has no terminal for a sudo password: say so now, not as a generic
# "Docker didn't answer" (the finish trap records the failure). `sudo -n docker --version`
# runs only the docker client (it never contacts the daemon) and succeeds exactly when
# docker runs through sudo without a password, under the same sudoers rules as `engine`.
# `sudo -n true` would refuse a rule that allows only docker; `sudo -n -l` can list without
# a password even when docker itself needs one.
if [ "$SCHEDULED" = true ] && engine_needs_sudo && ! sudo -n docker --version >/dev/null 2>&1; then
    NOTES+=("rootful Docker needs the docker group or passwordless sudo for scheduled backups")
    ui_error "Rootful Docker needs the docker group or passwordless sudo for scheduled backups."
    ui_error "Fix: add your user to the docker group, then reboot or restart your user manager:"
    echo "    sudo systemctl restart user@$(id -u)" >&2
    echo "  or allow passwordless sudo for docker." >&2
    exit 1
fi
# The same Docker that reset and destroy delete from, never a foreign one.
use_lab_docker_endpoint
# An unanswered query would read as "volume not found".
require_reachable_runtime

case "$TIMESTAMP" in
    */*|.*)
        ui_error "TIMESTAMP must be a folder name, without / or a leading dot."
        exit 1 ;;
esac

if [ ! -d "$BACKUP_DEST" ]; then
    ui_error "Backup destination $BACKUP_DEST does not exist."
    echo "  Mount your backup drive, or set BACKUP_DEST=/path/to/backup in"
    echo "  $AI_ENGINEERING_LAB_ENV_FILE (or in the environment for one run)."
    exit 1
fi

# One backup at a time: the timer must not start while one is running.
if command -v flock &>/dev/null; then
    mkdir -p "$(dirname "$AI_ENGINEERING_LAB_BACKUP_STATUS")"
    exec 9> "$(dirname "$AI_ENGINEERING_LAB_BACKUP_STATUS")/backup.lock"
    if ! flock -n 9; then
        ui_error "Another backup is already running."
        exit 1
    fi
fi

# Rootful Docker writes the archive as host root; hand it back to this user so
# cleanup_old_backups can delete it later. (Rootless Docker already
# writes as this user — a chown there would map to a subuid instead.)
CHOWN_CMD=":"
if [ "$DOCKER_MODE" != "rootless" ]; then
    CHOWN_CMD="chown $(id -u):$(id -g)"
fi

# Each volume becomes <vol>.tar.gz, written by a throwaway container so it
# preserves in-container ownership.
backup_volume() {
    local vol_name="$1"

    # Check if volume exists
    if ! engine volume inspect "$vol_name" &>/dev/null; then
        # It may be the runtime that stopped answering.
        require_reachable_runtime
        ui_warning "Skipping $vol_name (volume not found)"
        return
    fi

    echo -e "  ${DIM}Backing up $vol_name...${NC}"
    mkdir -p "$STAGING_DIR"
    engine run --rm \
        -v "$vol_name:/data:ro" \
        -v "$STAGING_DIR:/backup" \
        "$HELPER_IMAGE" \
        sh -c "tar czf '/backup/$vol_name.tar.gz' -C /data . && $CHOWN_CMD '/backup/$vol_name.tar.gz'"
    ARCHIVED=$((ARCHIVED + 1))
    ui_success "$vol_name"
}

backup_stack() {
    local stack="$1"
    echo
    echo -e "  Backing up ${BOLD}${STACK_NAMES[$stack]}${NC}..."
    IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
    for vol in "${vols[@]}"; do
        backup_volume "$vol"
    done
}

# The stacks a scheduled run covers: BACKUP_STACKS, or every stack.
configured_stacks() {
    local list
    list="$(backup_setting BACKUP_STACKS)"
    if [ -z "$list" ]; then
        printf '%s\n' "${STACK_ORDER[@]}"
        return
    fi
    local stack
    for stack in "${STACK_ORDER[@]}"; do
        case ",$list," in *",$stack,"*) echo "$stack" ;; esac
    done
}

# The settings the lab keeps outside the volumes: without them a new server
# can't tell who it is or what its stacks were set to. Only the four known
# files, under fixed names (restore.sh puts them back by those names).
backup_state() {
    [ "$(backup_setting BACKUP_STATE)" = yes ] || return 0
    local tmp n=0 name path
    tmp=$(mktemp -d) || return 1
    mkdir -p "$tmp/state"
    for name in env conf servers image-pins; do
        case "$name" in
            env) path="$AI_ENGINEERING_LAB_ENV_FILE" ;;
            conf) path="$AI_ENGINEERING_LAB_CONF" ;;
            servers) path="$AI_ENGINEERING_LAB_SERVERS" ;;
            image-pins) path="$AI_ENGINEERING_LAB_IMAGE_PINS" ;;
        esac
        [ -f "$path" ] || continue
        cp -L "$path" "$tmp/state/$name" || { rm -rf "$tmp"; return 1; }
        n=$((n + 1))
    done
    if [ "$n" -gt 0 ]; then
        mkdir -p "$STAGING_DIR"
        if ! (umask 077 && tar czf "$STAGING_DIR/$BACKUP_STATE_ARCHIVE" -C "$tmp" state); then
            rm -rf "$tmp"
            return 1
        fi
        echo
        ui_success "Settings and state ($n files)"
    fi
    rm -rf "$tmp"
}

# A volume copied while the database runs may not restore cleanly; a SQL dump
# always does. Skipped (with a note) when PostgreSQL isn't running or the dump
# fails, because the volume archive is still there.
backup_postgres_dump() {
    [ "$(backup_setting BACKUP_PG_DUMP)" = yes ] || return 0
    local user
    echo
    if [ "$(service_state ailab-postgres)" != running ]; then
        ui_warning "PostgreSQL isn't running — no SQL dump"
        NOTES+=("no SQL dump: PostgreSQL not running")
        return 0
    fi
    user=$(get_env_value POSTGRES_USER) || user=postgres
    mkdir -p "$STAGING_DIR"
    echo -e "  ${DIM}Dumping PostgreSQL...${NC}"
    if engine exec ailab-postgres pg_dumpall -U "$user" | gzip > "$STAGING_DIR/$BACKUP_PG_DUMP_FILE"; then
        ui_success "PostgreSQL dump"
    else
        rm -f "$STAGING_DIR/$BACKUP_PG_DUMP_FILE"
        ui_warning "The PostgreSQL dump failed — the volume archive is still saved"
        NOTES+=("SQL dump failed")
    fi
}

# Give the finished backup its name. A TIMESTAMP that was used before gets the
# new archives added to its folder.
save_backup() {
    if [ -d "$FINAL_DIR" ]; then
        mv -f "$STAGING_DIR"/* "$FINAL_DIR"/
        rmdir "$STAGING_DIR"
    else
        mv "$STAGING_DIR" "$FINAL_DIR"
    fi
}

# The folders retention manages, oldest first: named by this script and holding
# a backup. Anything else in the directory is left alone.
list_timestamped_backups() {
    local dir
    find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | sort | while IFS= read -r dir; do
        [[ "${dir##*/}" =~ ^[0-9]{8}-[0-9]{6}$ ]] || continue
        if backup_dir_has_data "$dir"; then echo "$dir"; fi
    done
}

cleanup_old_backups() {
    echo
    if ! [[ "$MAX_BACKUPS" =~ ^0*[1-9][0-9]{0,8}$ ]]; then
        ui_warning "MAX_BACKUPS=$MAX_BACKUPS isn't a whole number, 1 or more — no old backup was removed."
        return
    fi
    local keep=$((10#$MAX_BACKUPS))
    echo -e "  ${DIM}Cleaning up old backups (keeping last $keep)...${NC}"

    local backups=() dir
    mapfile -t backups < <(list_timestamped_backups)
    local excess=$((${#backups[@]} - keep))
    if [ "$excess" -le 0 ]; then
        echo -e "  ${DIM}No old backups to remove (${#backups[@]}/$keep).${NC}"
        return
    fi
    for dir in "${backups[@]}"; do
        [ "$excess" -gt 0 ] || break
        # Never the one just made, even if its TIMESTAMP is the oldest.
        [ "$dir" != "$FINAL_DIR" ] || continue
        echo "  Removing old backup: $(basename "$dir")"
        rm -rf "$dir"
        excess=$((excess - 1))
    done
}

CONFIGURED_LABEL=""
if [ "$ALL" = true ]; then
    selected="All stacks"
    [ "$SCHEDULED" = true ] && selected="Configured stacks"
else
    # Build menu options
    menu_options=("All stacks")
    if [ -n "$(backup_setting BACKUP_STACKS)" ]; then
        CONFIGURED_LABEL="Configured stacks ($(backup_setting BACKUP_STACKS))"
        menu_options+=("$CONFIGURED_LABEL")
    fi
    for stack in "${STACK_ORDER[@]}"; do
        menu_options+=("${STACK_NAMES[$stack]}")
    done

    selected=$(ui_choose "Back up which stack?" "${menu_options[@]}") || { echo "Cancelled."; exit 0; }
fi

RUN_STARTED=true
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

selected_stacks=()
case "$selected" in
    "All stacks")
        selected_stacks=("${STACK_ORDER[@]}")
        ;;
    "Configured stacks"*)
        mapfile -t selected_stacks < <(configured_stacks)
        ;;
    *)
        # Find the stack key from the selected name
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                selected_stacks=("$stack")
                break
            fi
        done
        ;;
esac

for stack in "${selected_stacks[@]}"; do
    backup_stack "$stack"
done

if [ "$ARCHIVED" -eq 0 ]; then
    echo
    ui_error "Nothing was backed up: no volume was found. No old backup was removed."
    exit 1
fi

for stack in "${selected_stacks[@]}"; do
    if [ "$stack" = postgres ]; then backup_postgres_dump; fi
done
backup_state
save_backup
LOCAL_OK=true

cleanup_old_backups

echo
ui_success "Backup complete"
echo -e "  ${DIM}Location: $FINAL_DIR${NC}"
# Show backup size
local_size=$(du -sh "$FINAL_DIR" 2>/dev/null | awk '{print $1}' || true)
if [ -n "$local_size" ]; then
    echo -e "  ${DIM}Size:     ${local_size}${NC}"
fi

# The local backup is safe by now; a failed copy off the server is an error of
# its own, so the timer and the menu header show it.
if [ -n "$REMOTE" ]; then
    if push_offsite "$FINAL_DIR"; then
        REMOTE_RESULT=ok
    else
        REMOTE_RESULT=failed
        NOTES+=("off-site copy failed")
        ui_error "The off-site copy failed. The backup is saved here, on this server only."
        echo "    Check it with: ./scripts/backup.sh --test-remote"
        exit 1
    fi
fi
