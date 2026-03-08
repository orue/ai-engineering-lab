#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
MAX_BACKUPS="${MAX_BACKUPS:-7}"

# Stack data (STACK_VOLUMES, STACK_NAMES, STACK_ORDER) defined in lib-homelab.sh

echo
echo -e "${BLUE}=== Homelab Containers — Backup ===${NC}"
echo

# Check prerequisites
if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed."
    exit 1
fi

if ! command -v rsync &>/dev/null; then
    echo "Error: rsync is not installed."
    echo "Install with: sudo apt install rsync"
    exit 1
fi

if [ ! -d "$BACKUP_DEST" ]; then
    echo "Error: Backup destination $BACKUP_DEST does not exist."
    echo "Mount your backup drive or set BACKUP_DEST environment variable."
    echo "  BACKUP_DEST=/path/to/backup ./scripts/backup.sh"
    exit 1
fi

backup_volume() {
    local vol_name="$1"
    local dest_dir="$BACKUP_DIR/$TIMESTAMP/$vol_name"

    # Check if volume exists
    if ! podman volume inspect "$vol_name" &>/dev/null; then
        echo "  Skipping $vol_name (volume not found)"
        return
    fi

    local vol_path
    vol_path=$(podman volume inspect "$vol_name" --format '{{.Mountpoint}}')

    echo "  Backing up $vol_name..."
    mkdir -p "$dest_dir"
    rsync -a --info=progress2 "$vol_path/" "$dest_dir/"
    echo "  Done: $dest_dir"
}

backup_stack() {
    local stack="$1"
    echo -e "Backing up ${BOLD}${STACK_NAMES[$stack]}${NC}..."
    IFS=',' read -ra vols <<< "${STACK_VOLUMES[$stack]}"
    for vol in "${vols[@]}"; do
        backup_volume "$vol"
    done
}

cleanup_old_backups() {
    echo
    echo "Cleaning up old backups (keeping last $MAX_BACKUPS)..."
    if [ -d "$BACKUP_DIR" ]; then
        local count
        count=$(find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | wc -l)
        if [ "$count" -gt "$MAX_BACKUPS" ]; then
            find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | sort | head -n "$((count - MAX_BACKUPS))" | while read -r dir; do
                echo "  Removing old backup: $(basename "$dir")"
                rm -rf "$dir"
            done
        else
            echo "  No old backups to remove ($count/$MAX_BACKUPS)."
        fi
    fi
}

# Main menu
echo -e "${BOLD}What would you like to back up?${NC}"
echo
echo -e "  ${CYAN}1${NC}) All stacks"
j=2
for stack in "${STACK_ORDER[@]}"; do
    printf "  ${CYAN}%2d${NC}) %s\n" "$j" "${STACK_NAMES[$stack]}"
    (( j++ ))
done
echo -e "  ${DIM}q) Quit${NC}"
echo
read -rp "  Choose: " choice

case "$choice" in
    1)
        mkdir -p "$BACKUP_DIR/$TIMESTAMP"
        for stack in "${STACK_ORDER[@]}"; do
            backup_stack "$stack"
        done
        ;;
    q|Q) echo "Bye."; exit 0 ;;
    *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 2 ] && [ "$choice" -le $(( ${#STACK_ORDER[@]} + 1 )) ]; then
            backup_stack "${STACK_ORDER[$((choice - 2))]}"
        else
            echo "Invalid choice."; exit 1
        fi
        ;;
esac

cleanup_old_backups

echo
echo -e "${GREEN}=== Backup complete ===${NC}"
echo "Location: $BACKUP_DIR/$TIMESTAMP"
