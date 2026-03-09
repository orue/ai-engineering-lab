#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"

# Stack data is defined in lib-homelab.sh (single source of truth)

ui_header "Homelab Containers — Restore"

# --- Prerequisites ---

if ! command -v podman &>/dev/null; then
    ui_error "podman is not installed."
    exit 1
fi

if ! command -v rsync &>/dev/null; then
    ui_error "rsync is not installed."
    echo "  Install with: sudo apt install rsync"
    exit 1
fi

if [ ! -d "$BACKUP_DIR" ]; then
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
        vols=$(find "$dir" -maxdepth 1 -mindepth 1 -type d -printf '%f ' 2>/dev/null || ls -1 "$dir" | tr '\n' ' ')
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
        if systemctl --user is-active "$svc" &>/dev/null; then
            echo -e "  ${DIM}Stopping $svc...${NC}"
            systemctl --user stop "$svc"
        fi
    done
}

start_stack_services() {
    local stack="$1"
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if systemctl --user is-enabled "$svc" &>/dev/null 2>&1; then
            echo -e "  ${DIM}Starting $svc...${NC}"
            systemctl --user start "$svc"
        fi
    done
}

restore_volume() {
    local vol_name="$1"
    local backup_path="$2"

    if [ ! -d "$backup_path" ]; then
        ui_warning "Skipping $vol_name (not in this backup)"
        return 1
    fi

    # Ensure volume exists
    if ! podman volume inspect "$vol_name" &>/dev/null; then
        echo -e "  ${DIM}Creating volume $vol_name...${NC}"
        podman volume create "$vol_name"
    fi

    local vol_path
    vol_path=$(podman volume inspect "$vol_name" --format '{{.Mountpoint}}')

    echo -e "  ${DIM}Restoring $vol_name...${NC}"
    rsync -a --delete --info=progress2 "$backup_path/" "$vol_path/"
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
        if [ -d "$backup_path/$vol" ]; then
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

    # Remove containers so volumes aren't in use
    for vol in "${vols[@]}"; do
        local containers
        containers=$(podman ps -a --filter "volume=$vol" --format '{{.Names}}' 2>/dev/null || true)
        for ctr in $containers; do
            echo -e "  ${DIM}Removing container $ctr...${NC}"
            podman rm -f "$ctr" 2>/dev/null || true
        done
    done

    # Restore each volume
    for vol in "${vols[@]}"; do
        restore_volume "$vol" "$backup_path/$vol"
    done

    # Restart services
    start_stack_services "$stack"

    ui_success "${STACK_NAMES[$stack]} restored and restarted"
}

# --- Main ---

select_backup
echo
echo -e "  Selected: ${GREEN}$(basename "$SELECTED_BACKUP")${NC}"
echo

# Build restore menu options
restore_options=("All stacks")
for stack in "${STACK_ORDER[@]}"; do
    restore_options+=("${STACK_NAMES[$stack]}")
done

selected=$(ui_choose "Restore which stack?" "${restore_options[@]}") || { echo "Cancelled."; exit 0; }

case "$selected" in
    "All stacks")
        if ui_confirm "This will overwrite ALL current volume data. Continue?"; then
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
