#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "postgresql"

ui_header "PostgreSQL + CloudBeaver Installer"

check_install_prereqs postgresql

# Check for environment file
if [ ! -f "$QUADLET_DIR/.env" ]; then
    ui_warning "$QUADLET_DIR/.env not found."
    echo "  Copy .env.example and configure it:"
    echo "    cp $PROJECT_DIR/.env.example $QUADLET_DIR/.env"
    echo
    if ! ui_confirm "Continue without .env?"; then
        exit 1
    fi
fi

# CloudBeaver replaced pgAdmin: servers installed earlier lack its settings.
ensure_env_value CB_ADMIN_NAME cbadmin
ensure_real_secret CB_ADMIN_PASSWORD cloudbeaver-data
ensure_real_secret POSTGRES_PASSWORD postgresql-data

was_installed=false
is_stack_installed postgresql && was_installed=true

# The pgAdmin container of an earlier install. Its volume (pgadmin-data) is
# kept; remove it with "Uninstall / Reset → Remove leftovers" when not needed.
if [ "$was_installed" = true ]; then
    if is_docker; then
        : # `up --remove-orphans` below removes the container
    elif [ -f "$QUADLET_DIR/pgadmin.container" ]; then
        echo "Retiring pgAdmin (replaced by CloudBeaver; its data volume pgadmin-data is kept)..."
        systemctl --user stop pgadmin.service 2>/dev/null || true
        rm -f "$QUADLET_DIR/pgadmin.container" "$QUADLET_DIR/pgadmin.volume"
        systemctl --user daemon-reload
    fi
fi

echo "Staging stack files..."
stage_stack "postgresql"

# CloudBeaver starts with the database already registered (host, database and
# user; the password is asked once). An existing connection list is kept.
echo "Preparing CloudBeaver..."
ensure_stack_volumes "postgresql"
db=$(get_env_value POSTGRES_DB 2>/dev/null || true)
dbuser=$(get_env_value POSTGRES_USER 2>/dev/null || true)
db="${db:-postgres}"
dbuser="${dbuser:-postgres}"
volume_write_file cloudbeaver-data GlobalConfiguration/.dbeaver/data-sources.json --if-missing << JSON
{
  "folders": {},
  "connections": {
    "postgresql-ai-engineering-lab": {
      "provider": "postgresql",
      "driver": "postgres-jdbc",
      "name": "AI Engineering Lab (PostgreSQL)",
      "save-password": false,
      "configuration": {
        "host": "postgresql",
        "port": "5432",
        "database": "$db",
        "url": "jdbc:postgresql://postgresql:5432/$db",
        "type": "dev",
        "auth-model": "native",
        "user": "$dbuser"
      }
    }
  }
}
JSON

echo "Starting PostgreSQL + CloudBeaver..."
start_stack "postgresql"
# The image, preload setting or settings may have changed under a running service.
[ "$was_installed" = false ] || apply_stack "postgresql"

# Extensions: pg_stat_statements needs the preload setting (set in the
# definition); the extensions themselves are created here, in template1 (so new
# databases get them) and in the databases that exist. Doing it here instead of
# an init script also covers a data volume that already existed.
echo "Waiting for PostgreSQL..."
if wait_for_container postgresql 120; then
    echo "Creating extensions (vector, pg_stat_statements)..."
    for target in template1 postgres "$db"; do
        for ext in vector pg_stat_statements; do
            pg_exec "$target" "CREATE EXTENSION IF NOT EXISTS $ext" >/dev/null \
                || ui_warning "Couldn't create extension $ext in $target"
        done
    done
else
    ui_warning "PostgreSQL isn't healthy yet, so the extensions weren't created."
    echo "  Re-run this installer once it is: ./scripts/install-postgresql.sh"
fi

echo
ui_success "PostgreSQL + CloudBeaver installed"
echo "  PostgreSQL:  localhost:5432"
echo "  CloudBeaver: http://localhost:8978"
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "postgresql"
refresh_dashboard_status
