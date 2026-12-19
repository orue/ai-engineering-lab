#!/usr/bin/env bash
# install-mongodb.sh — Install the MongoDB stack, a document database.
set -euo pipefail
# cspell:words INITDB

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "mongodb"

ui_header "MongoDB (document database) Installer"

check_install_prereqs mongodb

if ! why=$(mongodb_cpu_ok); then
    ui_warning "$why"
    echo "  MongoDB would stop at start with \"Illegal instruction\"."
    ui_confirm "Install anyway?" || exit 1
fi

# MongoDB makes the root user from these only on an empty volume, so the
# password is generated only then; later changes go through mongosh.
ensure_env_value MONGO_INITDB_ROOT_USERNAME admin
ensure_real_secret MONGO_INITDB_ROOT_PASSWORD ailab-mongodb-data
if ! env_has MONGO_INITDB_ROOT_PASSWORD; then
    # Without a password the container would start without access control.
    ui_error "The ailab-mongodb-data volume exists, but MONGO_INITDB_ROOT_PASSWORD isn't in .env."
    echo "  Put the root password the volume was made with in .env, then run this again."
    exit 1
fi

was_installed=false
is_stack_installed mongodb && was_installed=true

echo "Staging stack files..."
stage_stack "mongodb"
# Writes mongodb.env (the root user and password) from .env.
copy_stack_config_files "mongodb"

ensure_stack_volumes "mongodb"
echo "Starting MongoDB..."
start_stack "mongodb"
[ "$was_installed" = false ] || apply_stack "mongodb"

echo "Waiting for MongoDB..."
wait_for_container ailab-mongodb 120 \
    || ui_warning "MongoDB isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-mongodb' || echo 'journalctl --user -u ailab-mongodb.service')"

echo
ui_success "MongoDB installed"
echo "  Connect:  mongodb://$(get_env_value MONGO_INITDB_ROOT_USERNAME):<password>@localhost:27017/?authSource=admin"
echo "            The password is MONGO_INITDB_ROOT_PASSWORD in .env."
echo "  GUI:      MongoDB Compass on your own computer (docs/access/mongodb.md)."
echo "  From JupyterLab on this server: ailab-mongodb:27017."
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "mongodb"
refresh_dashboard_status
