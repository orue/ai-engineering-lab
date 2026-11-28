#!/usr/bin/env bash
# restore.sh — Restore stack volumes from a backup made by backup.sh
#
# Usage: ./scripts/restore.sh [--from <backup-dir>] [--all] [--yes]
#   --from   Backup directory to restore (skips the backup picker)
#   --all    Restore every stack found in the backup (skips the stack picker)
#   --yes    Don't ask before overwriting volume data
# Env: BACKUP_DEST (default: BACKUP_DEST= in .env, else /mnt/backup)
#
# Every archive of a stack is read through before the stack is stopped; if one
# can't be read, that stack is left as it is. A volume that fails to restore is
# named at the end, the other volumes and stacks are still restored, and the
# script exits with an error. Volumes the backup doesn't hold are left alone.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

BACKUP_DEST="$(backup_dest)"
BACKUP_DIR="$BACKUP_DEST/ai-engineering-lab"

SELECTED_BACKUP=""
restore_all=false
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --from) SELECTED_BACKUP="${2:-}"; shift ;;
        --all) restore_all=true ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,/^set /{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

# Stack data is defined in lib-ai-engineering-lab.sh (single source of truth)

ui_header "AI-LAB — Restore"

# --- Prerequisites ---

exit_if_no_runtime "restore into"

if [ -n "$SELECTED_BACKUP" ]; then
    if [ ! -d "$SELECTED_BACKUP" ]; then
        ui_error "Backup $SELECTED_BACKUP does not exist."
        exit 1
    fi
elif [ ! -d "$BACKUP_DIR" ]; then
    ui_error "Backup directory $BACKUP_DIR does not exist."
    echo "  Mount your backup drive, or set BACKUP_DEST=/path/to/backup in"
    echo "  $AI_ENGINEERING_LAB_ENV_FILE (or in the environment for one run)."
    exit 1
fi

# --- List available backups ---

# Newest first. Hidden folders are backup.sh's unfinished runs.
list_backups() {
    local dir
    find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d ! -name '.*' | sort -r | while IFS= read -r dir; do
        if backup_dir_has_data "$dir"; then echo "$dir"; fi
    done
}

select_backup() {
    local backups=()
    local backup_labels=()
    while IFS= read -r dir; do
        backups+=("$dir")
        local name size
        name=$(basename "$dir")
        size=$(du -sh "$dir" 2>/dev/null | awk '{print $1}' || echo "?")
        local vols
        vols=$(find "$dir" -maxdepth 1 -mindepth 1 \( -type d -o -name '*.tar.gz' \) -printf '%f ' 2>/dev/null | sed 's/\.tar\.gz//g')
        backup_labels+=("$name  (${size})  ${vols}")
    done < <(list_backups)

    if [ ${#backups[@]} -eq 0 ]; then
        ui_warning "No backups found in $BACKUP_DIR"
        exit 1
    fi

    local selected
    selected=$(ui_choose "Select a backup" "${backup_labels[@]}") || { echo "Cancelled."; exit 0; }

    # Find matching backup by label
    local i
    for (( i=0; i<${#backup_labels[@]}; i++ )); do
        if [ "${backup_labels[$i]}" = "$selected" ]; then
            SELECTED_BACKUP="${backups[$i]}"
            return
        fi
    done
    echo "Invalid selection."
    exit 1
}

# --- Restore functions ---

stop_stack_services() {
    local stack="$1"
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if [ "$(service_state "$svc")" = "running" ]; then
            echo -e "  ${DIM}Stopping $svc...${NC}"
            service_ctl stop "$svc"
        fi
    done
}

# A service that won't start is noted in FAILED and the rest are still started.
start_stack_services() {
    local stack="$1" ok=0
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if [ "$(service_state "$svc")" != "not-installed" ]; then
            echo -e "  ${DIM}Starting $svc...${NC}"
            if ! service_ctl start "$svc"; then
                ui_error "Couldn't start $svc"
                FAILED+=("$svc (didn't start)")
                ok=1
            fi
        fi
    done
    return "$ok"
}

# A backup holds each volume as <vol>.tar.gz (current format) or as a plain
# <vol>/ directory (older rsync-based backups). Both are loaded through a
# throwaway container, so it works for Podman and Docker alike.

# An empty <vol>/ directory holds nothing to restore, and loading it would only
# empty the volume. One this user can't list counts as holding data.
is_empty_dir() {
    [ -d "$1" ] && [ -r "$1" ] && [ -x "$1" ] && [ -z "$(ls -A "$1")" ]
}

backup_has_volume() {
    [ -f "$1/$2.tar.gz" ] || { [ -d "$1/$2" ] && ! is_empty_dir "$1/$2"; }
}

# Read the backup's copy of a volume to the end, changing nothing.
check_volume_backup() {
    local vol_name="$1"
    local backup_path="$2"

    local src check_cmd
    if [ -f "$backup_path/$vol_name.tar.gz" ]; then
        src="$backup_path"
        check_cmd="tar tzf '/backup/$vol_name.tar.gz' >/dev/null"
    else
        src="$backup_path/$vol_name"
        check_cmd="find /backup -type f -exec cat {} + >/dev/null"
    fi

    engine run --rm -v "$src:/backup:ro" "$HELPER_IMAGE" sh -c "$check_cmd"
}

# Replace a volume's contents with the backup's copy. Returns non-zero on
# failure; it's called where `set -e` is off, so each step checks itself.
restore_volume() {
    local vol_name="$1"
    local backup_path="$2"

    local src load_cmd
    if [ -f "$backup_path/$vol_name.tar.gz" ]; then
        src="$backup_path"
        load_cmd="tar xzf '/backup/$vol_name.tar.gz' -C /data"
    else
        src="$backup_path/$vol_name"
        load_cmd="cp -a /backup/. /data/"
    fi

    # Ensure volume exists
    if ! engine volume inspect "$vol_name" &>/dev/null; then
        echo -e "  ${DIM}Creating volume $vol_name...${NC}"
        engine volume create "$vol_name" >/dev/null || return 1
    fi

    echo -e "  ${DIM}Restoring $vol_name...${NC}"
    engine run --rm \
        -v "$vol_name:/data" \
        -v "$src:/backup:ro" \
        "$HELPER_IMAGE" \
        sh -c "find /data -mindepth 1 -delete && $load_cmd" || return 1
    ui_success "$vol_name restored"
}

# Call it plainly, not in a condition: a service that won't stop must end the
# script (`set -e`) before its data is touched. Failures go in FAILED.
restore_stack() {
    local stack="$1"
    local backup_path="$2"

    echo
    echo -e "  Restoring ${BOLD}${STACK_NAMES[$stack]}${NC}..."

    # The stack's volumes that this backup holds
    IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
    local present=() absent=() vol
    for vol in "${vols[@]}"; do
        if backup_has_volume "$backup_path" "$vol"; then
            present+=("$vol")
        else
            absent+=("$vol")
        fi
    done

    if [ ${#present[@]} -eq 0 ]; then
        ui_warning "No volumes for ${STACK_NAMES[$stack]} found in this backup"
        return
    fi

    for vol in "${absent[@]}"; do
        if is_empty_dir "$backup_path/$vol"; then
            ui_warning "Skipping $vol (its folder in this backup is empty)"
        else
            ui_warning "Skipping $vol (not in this backup)"
        fi
    done

    # Check every copy before anything is stopped or changed
    echo -e "  ${DIM}Checking the backup...${NC}"
    local unreadable=false
    for vol in "${present[@]}"; do
        if ! check_volume_backup "$vol" "$backup_path"; then
            ui_error "$vol: can't read its backup (damaged, or the check couldn't run — see above)"
            FAILED+=("$vol (backup unreadable, volume unchanged)")
            unreadable=true
        fi
    done
    if [ "$unreadable" = true ]; then
        ui_warning "${STACK_NAMES[$stack]} left as it is: nothing was stopped or changed"
        return
    fi

    # Stop services before restoring
    stop_stack_services "$stack"

    # Podman: remove containers so systemd recreates them on start. (Docker
    # keeps its stopped containers — compose owns them — and restarts them.)
    if ! is_docker; then
        for vol in "${vols[@]}"; do
            local containers
            containers=$(engine ps -a --filter "volume=$vol" --format '{{.Names}}' 2>/dev/null || true)
            for ctr in $containers; do
                echo -e "  ${DIM}Removing container $ctr...${NC}"
                engine rm -f "$ctr" 2>/dev/null || true
            done
        done
    fi

    # Restore each volume
    local failed=false
    for vol in "${present[@]}"; do
        if ! restore_volume "$vol" "$backup_path"; then
            ui_error "$vol failed to restore — it may be empty or incomplete"
            FAILED+=("$vol (may be empty or incomplete)")
            failed=true
        fi
    done

    # Restart services
    start_stack_services "$stack" || failed=true

    if [ "$failed" = true ]; then
        ui_warning "${STACK_NAMES[$stack]} was not fully restored"
    else
        ui_success "${STACK_NAMES[$stack]} restored and restarted"
    fi
}

# --- Main ---

[ -n "$SELECTED_BACKUP" ] || select_backup
# A relative path would reach the helper container as a volume name.
SELECTED_BACKUP="$(CDPATH='' cd -- "$SELECTED_BACKUP" && pwd)"
FAILED=()
echo
echo -e "  Selected: ${GREEN}$(basename "$SELECTED_BACKUP")${NC}"
echo

if [ "$restore_all" = true ]; then
    selected="All stacks"
else
    # Build restore menu options
    restore_options=("All stacks")
    for stack in "${STACK_ORDER[@]}"; do
        restore_options+=("${STACK_NAMES[$stack]}")
    done

    selected=$(ui_choose "Restore which stack?" "${restore_options[@]}") || { echo "Cancelled."; exit 0; }
fi

case "$selected" in
    "All stacks")
        if [ "$assume_yes" = true ] || ui_confirm "This will overwrite ALL current volume data. Continue?"; then
            for stack in "${STACK_ORDER[@]}"; do
                restore_stack "$stack" "$SELECTED_BACKUP"
            done
        else
            echo "Cancelled."
            exit 0
        fi
        ;;
    *)
        for stack in "${STACK_ORDER[@]}"; do
            if [ "${STACK_NAMES[$stack]}" = "$selected" ]; then
                if [ "$assume_yes" = true ] || ui_confirm "This will overwrite ${STACK_NAMES[$stack]} volume data. Continue?"; then
                    restore_stack "$stack" "$SELECTED_BACKUP"
                else
                    echo "Cancelled."
                    exit 0
                fi
                break
            fi
        done
        ;;
esac

echo
if [ ${#FAILED[@]} -gt 0 ]; then
    ui_error "Restore finished with errors:"
    printf '    %s\n' "${FAILED[@]}"
    exit 1
fi
ui_success "Restore complete"
