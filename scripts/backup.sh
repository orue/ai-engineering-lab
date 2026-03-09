#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
MAX_BACKUPS="${MAX_BACKUPS:-7}"

# Stack data (STACK_VOLUMES, STACK_NAMES, STACK_ORDER) defined in lib-homelab.sh

ui_header "Homelab Containers — Backup"

# Check prerequisites
if ! command -v podman &>/dev/null; then
    ui_error "podman is not installed."
    exit 1
fi

if ! command -v rsync &>/dev/null; then
    ui_error "rsync is not installed."
    echo "  Install with: sudo apt install rsync"
    exit 1
fi

if [ ! -d "$BACKUP_DEST" ]; then
    ui_error "Backup destination $BACKUP_DEST does not exist."
    echo "  Mount your backup drive or set BACKUP_DEST environment variable."
    echo "  BACKUP_DEST=/path/to/backup ./scripts/backup.sh"
    exit 1
fi

backup_volume() {
    local vol_name="$1"
    local dest_dir="$BACKUP_DIR/$TIMESTAMP/$vol_name"

    # Check if volume exists
    if ! podman volume inspect "$vol_name" &>/dev/null; then
        ui_warning "Skipping $vol_name (volume not found)"
        return
    fi

    local vol_path
    vol_path=$(podman volume inspect "$vol_name" --format '{{.Mountpoint}}')

    echo -e "  ${DIM}Backing up $vol_name...${NC}"
    mkdir -p "$dest_dir"
    rsync -a --info=progress2 "$vol_path/" "$dest_dir/"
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

cleanup_old_backups() {
    echo
    echo -e "  ${DIM}Cleaning up old backups (keeping last $MAX_BACKUPS)...${NC}"
    if [ -d "$BACKUP_DIR" ]; then
        local count
        count=$(find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | wc -l)
        if [ "$count" -gt "$MAX_BACKUPS" ]; then
            find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | sort | head -n "$((count - MAX_BACKUPS))" | while read -r dir; do
                echo "  Removing old backup: $(basename "$dir")"
                rm -rf "$dir"
            done
        else
            echo -e "  ${DIM}No old backups to remove ($count/$MAX_BACKUPS).${NC}"
        fi
    fi
}

# Build menu options
menu_options=("All stacks")
for stack in "${STACK_ORDER[@]}"; do
    menu_options+=("${STACK_NAMES[$stack]}")
done

selected=$(ui_choose "Back up which stack?" "${menu_options[@]}") || { echo "Cancelled."; exit 0; }

case "$selected" in
    "All stacks")
        mkdir -p "$BACKUP_DIR/$TIMESTAMP"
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

cleanup_old_backups

echo
ui_success "Backup complete"
echo -e "  ${DIM}Location: $BACKUP_DIR/$TIMESTAMP${NC}"
# Show backup size
if [ -d "$BACKUP_DIR/$TIMESTAMP" ]; then
    local_size=$(du -sh "$BACKUP_DIR/$TIMESTAMP" 2>/dev/null | awk '{print $1}' || true)
    if [ -n "$local_size" ]; then
        echo -e "  ${DIM}Size:     ${local_size}${NC}"
    fi
fi
