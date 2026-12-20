#!/usr/bin/env bash
# restore.sh — Restore stack volumes from a backup made by backup.sh
#
# Usage: ./scripts/restore.sh [--from <backup-dir>] [--all | --state] [--yes]
#   --from   Backup directory to restore (skips the backup picker)
#   --all    Restore every stack found in the backup (skips the stack picker)
#   --state  Restore only the settings: .env, the server list, image pins and
#            the settings file (state.tar.gz). Run it on a new server before
#            installing the stacks. A file that differs is first kept as
#            <file>.before-restore-<time>.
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
state_only=false
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --from) SELECTED_BACKUP="${2:-}"; shift ;;
        --all) restore_all=true ;;
        --state) state_only=true ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,/^set /{/^#/p;}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

# Stack data is defined in lib-ai-engineering-lab.sh (single source of truth)

# A conf that still records Podman: stop before anything is restored.
refuse_podman_record

ui_header "AI-LAB — Restore"

# --- Prerequisites ---

if [ "$state_only" != true ]; then
    exit_if_no_runtime "restore into"
    # Restoring overwrites volumes: only this server's own Docker, confirmed.
    use_lab_docker_endpoint
    require_reachable_runtime
fi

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
# throwaway container.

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

# After the conf is restored: keep this server's own RUNTIME and DOCKER_MODE.
# With none recorded, a restored Podman record (and its DOCKER_MODE) is dropped.
# Usage: keep_runtime_record <own runtime> <own docker mode>
keep_runtime_record() {
    local own_runtime="$1" own_mode="$2" restored
    restored=$(get_config_value RUNTIME 2>/dev/null || true)
    if [ -n "$own_runtime" ]; then
        set_config_value RUNTIME "$own_runtime"
        if [ -n "$own_mode" ]; then
            set_config_value DOCKER_MODE "$own_mode"
        elif [ "$restored" = podman ]; then
            unset_config_value DOCKER_MODE
        fi
    elif [ "$restored" = podman ]; then
        unset_config_value RUNTIME
        unset_config_value DOCKER_MODE
    fi
    if [ "$restored" = podman ]; then
        ui_warning "The backup recorded Podman, which is no longer supported; that record was not restored."
    fi
}

# Put back the settings archive. Only the four known files are accepted, and
# each goes to its fixed place, whatever the archive says.
restore_state() {
    local backup_path="$1" archive="$1/$BACKUP_STATE_ARCHIVE" tmp entry name path stamp n=0
    # This server's own runtime record, which the backup's conf must not replace.
    local own_runtime own_mode
    own_runtime=$(get_config_value RUNTIME 2>/dev/null || true)
    own_mode=$(get_config_value DOCKER_MODE 2>/dev/null || true)
    if [ ! -f "$archive" ]; then
        ui_error "This backup has no settings archive ($BACKUP_STATE_ARCHIVE)."
        echo "  It was made with BACKUP_STATE=no, or by an older version."
        return 1
    fi
    while IFS= read -r entry; do
        case "$entry" in
            state/|state/env|state/conf|state/servers|state/image-pins) ;;
            *) ui_error "The settings archive holds an unexpected entry ($entry); nothing was restored."; return 1 ;;
        esac
    done < <(tar tzf "$archive")
    tmp=$(mktemp -d) || return 1
    if ! tar xzf "$archive" -C "$tmp"; then
        rm -rf "$tmp"
        ui_error "Couldn't read the settings archive; nothing was restored."
        return 1
    fi
    stamp=$(date +%Y%m%d-%H%M%S)
    for name in env conf servers image-pins; do
        [ -f "$tmp/state/$name" ] || continue
        case "$name" in
            env) path="$AI_ENGINEERING_LAB_ENV_FILE" ;;
            conf) path="$AI_ENGINEERING_LAB_CONF" ;;
            servers) path="$AI_ENGINEERING_LAB_SERVERS" ;;
            image-pins) path="$AI_ENGINEERING_LAB_IMAGE_PINS" ;;
        esac
        mkdir -p "$(dirname "$path")"
        if [ -f "$path" ] && ! cmp -s "$tmp/state/$name" "$path"; then
            mv "$path" "$path.before-restore-$stamp"
            echo -e "  ${DIM}Kept the current file as $path.before-restore-$stamp${NC}"
        fi
        (umask 077 && cp "$tmp/state/$name" "$path") || { rm -rf "$tmp"; return 1; }
        [ "$name" != conf ] || keep_runtime_record "$own_runtime" "$own_mode"
        ui_success "$path"
        n=$((n + 1))
    done
    rm -rf "$tmp"
    [ "$n" -gt 0 ] || { ui_warning "The settings archive was empty."; return 0; }
}

# --- Main ---

[ -n "$SELECTED_BACKUP" ] || select_backup
# A relative path would reach the helper container as a volume name.
SELECTED_BACKUP="$(CDPATH='' cd -- "$SELECTED_BACKUP" && pwd)"
FAILED=()
echo
echo -e "  Selected: ${GREEN}$(basename "$SELECTED_BACKUP")${NC}"
echo

if [ "$state_only" = true ]; then
    selected="Settings only"
elif [ "$restore_all" = true ]; then
    selected="All stacks"
else
    # Build restore menu options
    restore_options=("All stacks")
    for stack in "${STACK_ORDER[@]}"; do
        restore_options+=("${STACK_NAMES[$stack]}")
    done
    restore_options+=("Settings only (.env, server list, image pins)")

    selected=$(ui_choose "Restore which stack?" "${restore_options[@]}") || { echo "Cancelled."; exit 0; }
fi

case "$selected" in
    "Settings only"*)
        if [ "$assume_yes" = true ] || ui_confirm "This replaces .env, the server list and the other settings with the backup's copies (the current ones are kept beside them). Continue?"; then
            restore_state "$SELECTED_BACKUP" || exit 1
            echo
            ui_success "Settings restored"
            exit 0
        else
            echo "Cancelled."
            exit 0
        fi
        ;;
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
