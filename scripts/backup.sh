#!/usr/bin/env bash
# backup.sh — Archive stack volumes to $BACKUP_DEST/ai-engineering-lab/<timestamp>/
#
# Usage: ./scripts/backup.sh [--all]
#   --all   Back up every stack without asking
# Env: BACKUP_DEST (default: BACKUP_DEST= in .env, else /mnt/backup),
#      MAX_BACKUPS (default 7; a whole number, 1 or more),
#      TIMESTAMP (default now — lets a caller know the output dir)
#
# Archives are written to a hidden .partial-* folder that is renamed to
# <timestamp> only when the whole run succeeds. A run that fails, or finds no
# volume to archive, saves nothing, removes no old backup and exits with an
# error. Afterwards the oldest backups beyond MAX_BACKUPS are removed: only
# folders named YYYYMMDD-HHMMSS that hold a backup, never this run's.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

BACKUP_DEST="$(backup_dest)"
BACKUP_DIR="$BACKUP_DEST/ai-engineering-lab"
TIMESTAMP="${TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
MAX_BACKUPS="${MAX_BACKUPS:-7}"
FINAL_DIR="$BACKUP_DIR/$TIMESTAMP"
STAGING_DIR="$BACKUP_DIR/.partial-$TIMESTAMP.$$"
ARCHIVED=0

# Stack data (STACK_VOLUMES, STACK_NAMES, STACK_ORDER) defined in lib-ai-engineering-lab.sh

ui_header "AI-LAB — Backup"

exit_if_no_runtime "back up"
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

# Rootful Docker writes the archive as host root; hand it back to this user so
# cleanup_old_backups can delete it later. (Rootless Podman/Docker already
# write as this user — a chown there would map to a subuid instead.)
CHOWN_CMD=":"
if is_docker && [ "$DOCKER_MODE" != "rootless" ]; then
    CHOWN_CMD="chown $(id -u):$(id -g)"
fi

# Each volume becomes <vol>.tar.gz, written by a throwaway container so it
# works for any runtime and preserves in-container ownership. The archive is
# runtime-neutral: restore.sh can load it into Podman or Docker.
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

# EXIT trap: whatever is still in the staging folder belongs to a failed run.
discard_unfinished_backup() {
    [ -d "$STAGING_DIR" ] || return 0
    rm -rf "$STAGING_DIR"
    ui_error "Backup failed — nothing was saved, and no old backup was removed."
}

# Give the finished backup its name. A TIMESTAMP that was used before gets the
# new archives added to its folder.
save_backup() {
    if [ -d "$FINAL_DIR" ]; then
        mv -f "$STAGING_DIR"/*.tar.gz "$FINAL_DIR"/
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

if [ "${1:-}" = "--all" ]; then
    selected="All stacks"
else
    # Build menu options
    menu_options=("All stacks")
    for stack in "${STACK_ORDER[@]}"; do
        menu_options+=("${STACK_NAMES[$stack]}")
    done

    selected=$(ui_choose "Back up which stack?" "${menu_options[@]}") || { echo "Cancelled."; exit 0; }
fi

trap discard_unfinished_backup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

case "$selected" in
    "All stacks")
        for stack in "${STACK_ORDER[@]}"; do
            backup_stack "$stack"
        done
        ;;
    *)
        # Find the stack key from the selected name
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                backup_stack "$stack"
                break
            fi
        done
        ;;
esac

if [ "$ARCHIVED" -eq 0 ]; then
    echo
    ui_error "Nothing was backed up: no volume was found. No old backup was removed."
    exit 1
fi
save_backup

cleanup_old_backups

echo
ui_success "Backup complete"
echo -e "  ${DIM}Location: $FINAL_DIR${NC}"
# Show backup size
local_size=$(du -sh "$FINAL_DIR" 2>/dev/null | awk '{print $1}' || true)
if [ -n "$local_size" ]; then
    echo -e "  ${DIM}Size:     ${local_size}${NC}"
fi
