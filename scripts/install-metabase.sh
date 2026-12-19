#!/usr/bin/env bash
# install-metabase.sh — Install the Metabase stack, charts and dashboards over your data.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "metabase"

ui_header "Metabase Installer"

check_install_prereqs metabase

# Metabase keeps its questions, dashboards and users in PostgreSQL.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'metabase' database and role there yourself,"
    echo "  using METABASE_DB_PASSWORD from .env."
fi

# Made once and kept. The encryption key protects the data source passwords
# Metabase stores: lose it and they have to be typed in again.
ensure_env_secret METABASE_DB_PASSWORD 24
ensure_env_secret METABASE_ENCRYPTION_KEY 32
ensure_env_secret METABASE_SESSION_KEY 32

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Metabase database..."
    ensure_pg_database metabase METABASE_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed metabase && was_installed=true

echo "Staging stack files..."
stage_stack "metabase"
# Also writes metabase.env from .env.
copy_stack_config_files "metabase"

ensure_stack_volumes "metabase"
echo "Starting Metabase..."
start_stack "metabase"
[ "$was_installed" = false ] || apply_stack "metabase"

echo "Waiting for Metabase (the first start sets up its database; this can take a few minutes)..."
wait_for_container ailab-metabase 300 \
    || ui_warning "Metabase isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-metabase' || echo 'journalctl --user -u ailab-metabase.service')"

pg=$(lab_endpoint postgres ailab-postgres 5432 5432)
echo
ui_success "Metabase installed"
echo "  Metabase:  http://localhost:3002"
echo "  First visit: make the admin account in the browser. Until you do, anyone who opens the page can."
echo "  Data:      add the lab's PostgreSQL as a data source (host ${pg%:*}, port ${pg##*:})."
echo
print_status_hint "metabase"
refresh_dashboard_status
