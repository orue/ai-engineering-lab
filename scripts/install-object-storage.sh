#!/usr/bin/env bash
# install-object-storage.sh — Install the object storage stack (Garage, S3-compatible) or check an external S3 provider; create the key and buckets.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
# With an external provider there is nothing to install: check the access.
if stack_external object-storage; then
    ui_header "Object Storage (external S3 provider)"
    check_install_prereqs
    s3_sync_settings || exit 1
    s3_verify || exit 1
    echo
    ui_success "External object storage is ready; Garage is not installed."
    if is_stack_installed object-storage; then
        ui_warning "Garage is still installed here and nothing uses it now. Its data stays until you"
        echo "  remove it (menu: Remove a stack). Run each stack's installer to move it over."
    fi
    refresh_dashboard_status
    exit 0
fi
check_server_hint "object-storage"

ui_header "Object Storage (Garage) Installer"

check_install_prereqs object-storage

# Secrets are generated once and kept in .env: a re-install keeps them, so the
# data and the keys stay usable. GK + 24 hex characters is Garage's key format.
ensure_env_secret GARAGE_RPC_SECRET 32
ensure_env_secret GARAGE_ADMIN_TOKEN 32
env_has GARAGE_S3_ACCESS_KEY || ensure_env_value GARAGE_S3_ACCESS_KEY "GK$(random_secret 12)"
ensure_env_secret GARAGE_S3_SECRET_KEY 32

s3_sync_settings || exit 1
mapfile -t BUCKETS < <(s3_buckets)

was_installed=false
is_stack_installed object-storage && was_installed=true

echo "Staging stack files..."
stage_stack "object-storage"
copy_stack_config_files "object-storage"

ensure_stack_volumes "object-storage"
echo "Starting Garage..."
start_stack "object-storage"
# New definitions reach services that were already running.
[ "$was_installed" = false ] || apply_stack "object-storage"

garage() { engine exec ailab-garage /garage "$@"; }

echo "Waiting for Garage..."
if ! wait_for_container ailab-garage 90; then
    ui_error "Garage isn't healthy. Check: ${AI_ENGINEERING_LAB_RUNTIME} logs / journalctl --user -xeu ailab-garage"
    exit 1
fi

# One node, one zone: assign the node a role the first time.
# Capture first: grep -q exits at the first match and garage would get SIGPIPE.
garage_status=$(garage status 2>/dev/null) || garage_status=""
if [[ $garage_status == *"NO ROLE ASSIGNED"* ]]; then
    echo "Assigning the storage layout..."
    node_id=$(garage status 2>/dev/null | awk '/^[0-9a-f]{16}/ { print $1; exit }')
    [ -n "$node_id" ] || { ui_error "Couldn't read the node id from 'garage status'"; exit 1; }
    garage layout assign -z dc1 -c 100G "$node_id" >/dev/null
    garage layout apply --version 1 >/dev/null
    sleep 3
fi

access=$(get_env_value GARAGE_S3_ACCESS_KEY)
secret=$(get_env_value GARAGE_S3_SECRET_KEY)
if ! garage key info "$access" >/dev/null 2>&1; then
    echo "Creating the S3 access key..."
    garage key import --yes -n lab-key "$access" "$secret" >/dev/null
fi

for bucket in "${BUCKETS[@]}"; do
    if ! garage bucket info "$bucket" >/dev/null 2>&1; then
        echo "Creating bucket $bucket..."
        garage bucket create "$bucket" >/dev/null
    fi
    garage bucket allow --read --write --owner "$bucket" --key "$access" >/dev/null
done

echo
ui_success "Garage object storage installed"
echo "  S3 API:    http://localhost:3900  (region: garage, path-style addressing)"
echo "  Admin API: http://127.0.0.1:3903 on this server only (token: GARAGE_ADMIN_TOKEN in .env)"
echo "  Buckets:   ${BUCKETS[*]}"
echo "  Settings:  the S3_* variables in .env (stacks read only those)"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "object-storage"
refresh_dashboard_status
