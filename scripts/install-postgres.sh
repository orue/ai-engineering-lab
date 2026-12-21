#!/usr/bin/env bash
# install-postgres.sh — Install the PostgreSQL stack (with pgvector) and pgAdmin.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "postgres"

ui_header "PostgreSQL + pgAdmin Installer"

check_install_prereqs postgres

# Check for environment file
if [ ! -f "$AI_ENGINEERING_LAB_SETTINGS_DIR/.env" ]; then
    ui_warning "$AI_ENGINEERING_LAB_SETTINGS_DIR/.env not found."
    echo "  Copy .env.example and configure it:"
    echo "    cp $PROJECT_DIR/.env.example $AI_ENGINEERING_LAB_SETTINGS_DIR/.env"
    echo
    if ! ui_confirm "Continue without .env?"; then
        exit 1
    fi
fi

prepare_pgadmin
ensure_real_secret POSTGRES_PASSWORD ailab-postgres-data

was_installed=false
is_stack_installed postgres && was_installed=true
# wal_level=logical (for Debezium, in the streaming stack) needs a restart.
# Servers installed before it get one below; say so.
old_wal=""
[ "$(service_state ailab-postgres.service)" != running ] \
    || old_wal=$(pg_exec postgres "SHOW wal_level" 2>/dev/null || true)

echo "Staging stack files..."
stage_stack "postgres"
copy_stack_config_files "postgres"

echo "Starting PostgreSQL + pgAdmin..."
start_stack "postgres"
# The image, preload setting or settings may have changed under a running service.
[ "$was_installed" = false ] || apply_stack "postgres"

# Extensions: pg_stat_statements needs the preload setting (set in the
# definition); the extensions themselves are created here, in template1 (so new
# databases get them) and in the databases that exist. Doing it here instead of
# an init script also covers a data volume that already existed.
echo "Waiting for PostgreSQL..."
if wait_for_container ailab-postgres 120; then
    echo "Creating extensions (vector, pg_stat_statements)..."
    for target in template1 postgres "$db"; do
        for ext in vector pg_stat_statements; do
            pg_exec "$target" "CREATE EXTENSION IF NOT EXISTS $ext" >/dev/null \
                || ui_warning "Couldn't create extension $ext in $target"
        done
    done
    wal=$(pg_exec postgres "SHOW wal_level" 2>/dev/null || true)
    if [ "$wal" != logical ]; then
        ui_warning "PostgreSQL still runs with wal_level=${wal:-unknown}; the streaming stack needs logical."
        echo "  It takes a restart of PostgreSQL. Run this installer again, or: ./scripts/update.sh → Update All"
    elif [ -n "$old_wal" ] && [ "$old_wal" != logical ]; then
        echo "  PostgreSQL was restarted to turn on wal_level=logical (for the streaming stack)."
    fi
else
    ui_warning "PostgreSQL isn't healthy yet, so the extensions weren't created."
    echo "  Re-run this installer once it is: ./scripts/install-postgres.sh"
fi

echo
ui_success "PostgreSQL + pgAdmin installed"
echo "  PostgreSQL:  localhost:5432"
echo "  pgAdmin:     http://localhost:5050"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "postgres"
refresh_dashboard_status
