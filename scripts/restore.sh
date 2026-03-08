#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"

# Stack data is defined in lib-homelab.sh (single source of truth)
# STACK_NAMES, STACK_SERVICES, STACK_VOLUMES are all available via lib-homelab.sh

echo
echo -e "${BLUE}=== Homelab Containers — Restore ===${NC}"
echo

# --- Prerequisites ---

if ! command -v podman &>/dev/null; then
    echo "Error: podman is not installed."
    exit 1
fi

if ! command -v rsync &>/dev/null; then
    echo "Error: rsync is not installed."
    echo "Install with: sudo apt install rsync"
    exit 1
fi

if [ ! -d "$BACKUP_DIR" ]; then
    echo "Error: Backup directory $BACKUP_DIR does not exist."
    echo "Mount your backup drive or set BACKUP_DEST environment variable."
    echo "  BACKUP_DEST=/path/to/backup ./scripts/restore.sh"
    exit 1
fi

# --- List available backups ---

list_backups() {
    find "$BACKUP_DIR" -maxdepth 1 -mindepth 1 -type d | sort -r
}

select_backup() {
    local backups=()
    while IFS= read -r dir; do
        backups+=("$dir")
    done < <(list_backups)

    if [ ${#backups[@]} -eq 0 ]; then
        echo -e "${YELLOW}No backups found in $BACKUP_DIR${NC}"
        exit 1
    fi

    echo "Available backups:"
    echo
    local i=1
    for dir in "${backups[@]}"; do
        local name
        name=$(basename "$dir")
        # Show which volumes are in this backup
        local vols
        vols=$(find "$dir" -maxdepth 1 -mindepth 1 -type d -printf '%f ' 2>/dev/null || ls -1 "$dir" | tr '\n' ' ')
        echo -e "  ${CYAN}$i${NC}) $name"
        echo -e "     ${DIM}Volumes: ${vols}${NC}"
        (( i++ ))
    done
    echo -e "  ${DIM}q) Quit${NC}"
    echo
    read -rp "Select backup: " bchoice

    case "$bchoice" in
        q|Q) echo "Cancelled."; exit 0 ;;
        *)
            if [[ "$bchoice" =~ ^[0-9]+$ ]] && [ "$bchoice" -ge 1 ] && [ "$bchoice" -le ${#backups[@]} ]; then
                SELECTED_BACKUP="${backups[$((bchoice - 1))]}"
            else
                echo "Invalid choice."
                exit 1
            fi
            ;;
    esac
}

# --- Restore functions ---

stop_stack_services() {
    local stack="$1"
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if systemctl --user is-active "$svc" &>/dev/null; then
            echo "  Stopping $svc..."
            systemctl --user stop "$svc"
        fi
    done
}

start_stack_services() {
    local stack="$1"
    IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
    for svc in "${svcs[@]}"; do
        if systemctl --user is-enabled "$svc" &>/dev/null 2>&1; then
            echo "  Starting $svc..."
            systemctl --user start "$svc"
        fi
    done
}

restore_volume() {
    local vol_name="$1"
    local backup_path="$2"

    if [ ! -d "$backup_path" ]; then
        echo -e "  ${YELLOW}Skipping $vol_name (not in this backup)${NC}"
        return 1
    fi

    # Ensure volume exists
    if ! podman volume inspect "$vol_name" &>/dev/null; then
        echo "  Creating volume $vol_name..."
        podman volume create "$vol_name"
    fi

    local vol_path
    vol_path=$(podman volume inspect "$vol_name" --format '{{.Mountpoint}}')

    echo "  Restoring $vol_name..."
    rsync -a --delete --info=progress2 "$backup_path/" "$vol_path/"
    echo -e "  ${GREEN}✓${NC} $vol_name restored"
}

restore_stack() {
    local stack="$1"
    local backup_path="$2"

    echo
    echo -e "Restoring ${BOLD}${STACK_NAMES[$stack]}${NC}..."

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
        echo -e "  ${YELLOW}No volumes for $stack found in this backup${NC}"
        return
    fi

    # Stop services before restoring
    stop_stack_services "$stack"

    # Remove containers so volumes aren't in use
    for vol in "${vols[@]}"; do
        # Find and remove any containers using this volume
        local containers
        containers=$(podman ps -a --filter "volume=$vol" --format '{{.Names}}' 2>/dev/null || true)
        for ctr in $containers; do
            echo "  Removing container $ctr..."
            podman rm -f "$ctr" 2>/dev/null || true
        done
    done

    # Restore each volume
    for vol in "${vols[@]}"; do
        restore_volume "$vol" "$backup_path/$vol"
    done

    # Restart services
    start_stack_services "$stack"

    echo -e "  ${GREEN}${STACK_NAMES[$stack]} restored and restarted${NC}"
}

# --- Main ---

select_backup
echo
echo -e "Selected backup: ${GREEN}$(basename "$SELECTED_BACKUP")${NC}"
echo

echo -e "${BOLD}What would you like to restore?${NC}"
echo
echo -e "  ${CYAN}1${NC}) All stacks"
local j=2
for stack in "${STACK_ORDER[@]}"; do
    printf "  ${CYAN}%2d${NC}) %s\n" "$j" "${STACK_NAMES[$stack]}"
    (( j++ ))
done
echo -e "  ${DIM}q) Quit${NC}"
echo
read -rp "  Choose: " choice

case "$choice" in
    1)
        echo
        echo -e "${YELLOW}This will overwrite ALL current volume data with the backup.${NC}"
        read -rp "Are you sure? (y/N) " confirm
        if [[ ! "$confirm" =~ ^[Yy] ]]; then
            echo "Cancelled."
            exit 0
        fi
        for stack in "${STACK_ORDER[@]}"; do
            restore_stack "$stack" "$SELECTED_BACKUP"
        done
        ;;
    q|Q) echo "Cancelled."; exit 0 ;;
    *)
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 2 ] && [ "$choice" -le $(( ${#STACK_ORDER[@]} + 1 )) ]; then
            local_stack="${STACK_ORDER[$((choice - 2))]}"
            echo
            echo -e "${YELLOW}This will overwrite ${STACK_NAMES[$local_stack]} volume data with the backup.${NC}"
            read -rp "Are you sure? (y/N) " confirm
            if [[ ! "$confirm" =~ ^[Yy] ]]; then
                echo "Cancelled."
                exit 0
            fi
            restore_stack "$local_stack" "$SELECTED_BACKUP"
        else
            echo "Invalid choice."; exit 1
        fi
        ;;
esac

echo
echo -e "${GREEN}=== Restore complete ===${NC}"
