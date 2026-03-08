#!/usr/bin/env bash
set -euo pipefail

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
MAX_BACKUPS="${MAX_BACKUPS:-7}"

# Container stacks and their volume names
declare -A VOLUMES=(
    [postgresql]="postgresql-data pgadmin-data"
    [webserver]="caddy-config node-app"
    [mongodb]="mongodb-data"
    [ollama]="ollama-data"
    [jupyterhub]="jupyterhub-data"
    [python]="python-app"
    [dashboard]="dashboard-app dashboard-config"
    [caddy-proxy]="caddy-proxy-data caddy-proxy-config"
    [monitoring]="prometheus-data grafana-data"
)

echo "=== Homelab Containers Backup ==="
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
    echo "Backing up $stack..."
    for vol in ${VOLUMES[$stack]}; do  # word splitting intentional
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
echo "What would you like to back up?"
echo
echo "  1) All containers"
echo "  2) PostgreSQL + pgAdmin"
echo "  3) Web Server (Caddy + Node)"
echo "  4) MongoDB"
echo "  5) Ollama"
echo "  6) JupyterHub"
echo "  7) Python Backend"
echo "  8) Dashboard"
echo "  9) Caddy Proxy (TLS)"
echo " 10) Monitoring (Prometheus + Grafana)"
echo "  q) Quit"
echo
read -rp "Choice: " choice

case "$choice" in
    1)
        mkdir -p "$BACKUP_DIR/$TIMESTAMP"
        for stack in "${!VOLUMES[@]}"; do
            backup_stack "$stack"
        done
        ;;
    2) backup_stack "postgresql" ;;
    3) backup_stack "webserver" ;;
    4) backup_stack "mongodb" ;;
    5) backup_stack "ollama" ;;
    6) backup_stack "jupyterhub" ;;
    7) backup_stack "python" ;;
    8) backup_stack "dashboard" ;;
    9) backup_stack "caddy-proxy" ;;
    10) backup_stack "monitoring" ;;
    q|Q) echo "Bye."; exit 0 ;;
    *) echo "Invalid choice."; exit 1 ;;
esac

cleanup_old_backups

echo
echo "=== Backup complete ==="
echo "Location: $BACKUP_DIR/$TIMESTAMP"
