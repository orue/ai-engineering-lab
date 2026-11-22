#!/usr/bin/env bash
# restore.sh — Restore stack volumes from a backup made by backup.sh
#
# Usage: ./scripts/restore.sh [--from <backup-dir>] [--all] [--yes]
#   --from   Backup directory to restore (skips the backup picker)
#   --all    Restore every stack found in the backup (skips the stack picker)
#   --yes    Don't ask before overwriting volume data
# Env: BACKUP_DEST (default /mnt/backup)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"

SELECTED_BACKUP=""
restore_all=false
assume_yes=false
while [ $# -gt 0 ]; do
    case "$1" in
        --from) SELECTED_BACKUP="${2:-}"; shift ;;
        --all) restore_all=true ;;
        --yes|-y) assume_yes=true ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
    shift
done

# Stack data is defined in lib-homelab.sh (single source of truth)

ui_header "Homelab Containers — Restore"

# --- Prerequisites ---

if ! command -v "$HOMELAB_RUNTIME" &>/dev/null; then
    ui_error "$HOMELAB_RUNTIME is not installed."
    exit 1
fi

if [ -n "$SELECTED_BACKUP" ]; then
    if [ ! -d "$SELECTED_BACKUP" ]; then
        ui_error "Backup $SELECTED_BACKUP does not exist."
        exit 1
    fi
elif [ ! -d "$BACKUP_DIR" ]; then
    ui_error "Backup directory $BACKUP_DIR does not exist."
    echo "  Mount your backup drive or set BACKUP_DEST environment variable."
    echo "  BACKUP_DEST=/path/to/backup ./scripts/restore.sh"
    exit 1
fi

# --- List available backups ---

list_backups() {
    find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | sort -r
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
        vols=$(find "$dir" -maxdepth 1 -mindepth 1 \( -type d -o -name '*.tar.gz' \) -printf '%f ' 2>/dev/null | sed 's/\.tar\.gz//g' || ls -1 "$dir" | tr '\n' ' ')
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

start_stack_services() {
    local stack="$1"
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if [ "$(service_state "$svc")" != "not-installed" ]; then
            echo -e "  ${DIM}Starting $svc...${NC}"
            service_ctl start "$svc"
        fi
    done
}

# A backup holds each volume as <vol>.tar.gz (current format) or as a plain
# <vol>/ directory (older rsync-based backups). Both are loaded through a
# throwaway container, so it works for Podman and Docker alike.
backup_has_volume() {
    [ -f "$1/$2.tar.gz" ] || [ -d "$1/$2" ]
}

restore_volume() {
    local vol_name="$1"
    local backup_path="$2"

    local -a src_mount
    local load_cmd
    if [ -f "$backup_path/$vol_name.tar.gz" ]; then
        src_mount=(-v "$backup_path:/backup:ro")
        load_cmd="tar xzf '/backup/$vol_name.tar.gz' -C /data"
    elif [ -d "$backup_path/$vol_name" ]; then
        src_mount=(-v "$backup_path/$vol_name:/backup:ro")
        load_cmd="cp -a /backup/. /data/"
    else
        ui_warning "Skipping $vol_name (not in this backup)"
        return 1
    fi

    # Ensure volume exists
    if ! engine volume inspect "$vol_name" &>/dev/null; then
        echo -e "  ${DIM}Creating volume $vol_name...${NC}"
        engine volume create "$vol_name" >/dev/null
    fi

    echo -e "  ${DIM}Restoring $vol_name...${NC}"
    engine run --rm \
        -v "$vol_name:/data" \
        "${src_mount[@]}" \
        "$HELPER_IMAGE" \
        sh -c "find /data -mindepth 1 -delete && $load_cmd"
    ui_success "$vol_name restored"
}

restore_stack() {
    local stack="$1"
    local backup_path="$2"

    echo
    echo -e "  Restoring ${BOLD}${STACK_NAMES[$stack]}${NC}..."

    # Check if any volumes from this stack exist in the backup
    IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
    local has_volumes=false
    for vol in "${vols[@]}"; do
        if backup_has_volume "$backup_path" "$vol"; then
            has_volumes=true
            break
        fi
    done

    if [ "$has_volumes" = false ]; then
        ui_warning "No volumes for ${STACK_NAMES[$stack]} found in this backup"
        return
    fi

    # Stop services before restoring
    stop_stack_services "$stack"

    # Podman: remove containers so systemd recreates them on start. (Docker
    # keeps its stopped containers — compose owns them — and restarts them.)
    if ! is_docker; then
        for vol in "${vols[@]}"; do
            local containers
            containers=$(podman ps -a --filter "volume=$vol" --format '{{.Names}}' 2>/dev/null || true)
            for ctr in $containers; do
                echo -e "  ${DIM}Removing container $ctr...${NC}"
                podman rm -f "$ctr" 2>/dev/null || true
            done
        done
    fi

    # Restore each volume
    for vol in "${vols[@]}"; do
        restore_volume "$vol" "$backup_path" || true
    done

    # Restart services
    start_stack_services "$stack"

    ui_success "${STACK_NAMES[$stack]} restored and restarted"
}

# --- Main ---

[ -n "$SELECTED_BACKUP" ] || select_backup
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
                if ui_confirm "This will overwrite ${STACK_NAMES[$stack]} volume data. Continue?"; then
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
ui_success "Restore complete"
