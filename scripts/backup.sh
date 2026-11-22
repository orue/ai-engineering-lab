#!/usr/bin/env bash
# backup.sh — Archive stack volumes to $BACKUP_DEST/homelab-containers/<timestamp>/
#
# Usage: ./scripts/backup.sh [--all]
#   --all   Back up every stack without asking (used by switch-runtime.sh)
# Env: BACKUP_DEST (default /mnt/backup), MAX_BACKUPS (default 7),
#      TIMESTAMP (default now — lets a caller know the output dir)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-homelab.sh"

BACKUP_DEST="${BACKUP_DEST:-/mnt/backup}"
BACKUP_DIR="$BACKUP_DEST/homelab-containers"
TIMESTAMP="${TIMESTAMP:-$(date +%Y%m%d-%H%M%S)}"
MAX_BACKUPS="${MAX_BACKUPS:-7}"

# Stack data (STACK_VOLUMES, STACK_NAMES, STACK_ORDER) defined in lib-homelab.sh

ui_header "Homelab Containers — Backup"

# Check prerequisites
if ! command -v "$HOMELAB_RUNTIME" &>/dev/null; then
    ui_error "$HOMELAB_RUNTIME is not installed."
    exit 1
fi

if [ ! -d "$BACKUP_DEST" ]; then
    ui_error "Backup destination $BACKUP_DEST does not exist."
    echo "  Mount your backup drive or set BACKUP_DEST environment variable."
    echo "  BACKUP_DEST=/path/to/backup ./scripts/backup.sh"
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
    local dest_dir="$BACKUP_DIR/$TIMESTAMP"

    # Check if volume exists
    if ! engine volume inspect "$vol_name" &>/dev/null; then
        ui_warning "Skipping $vol_name (volume not found)"
        return
    fi

    echo -e "  ${DIM}Backing up $vol_name...${NC}"
    mkdir -p "$dest_dir"
    engine run --rm \
        -v "$vol_name:/data:ro" \
        -v "$dest_dir:/backup" \
        "$HELPER_IMAGE" \
        sh -c "tar czf '/backup/$vol_name.tar.gz' -C /data . && $CHOWN_CMD '/backup/$vol_name.tar.gz'"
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
