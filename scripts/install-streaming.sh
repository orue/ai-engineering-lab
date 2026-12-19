#!/usr/bin/env bash
# install-streaming.sh — Install the streaming stack (Kafka and Debezium).
set -euo pipefail
# cspell:words debezium appuser

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "streaming"

ui_header "Streaming (Kafka + Debezium) Installer"

check_install_prereqs streaming

# A login role with the REPLICATION attribute, for Debezium. No database of
# its own: it reads the databases it's granted. ensure_pg_database makes a
# role and a database together, so this is the role half.
# Usage: ensure_pg_replication_role <name> <password .env key>
ensure_pg_replication_role() {
    local name="$1" key="$2" pass found
    pass=$(get_env_value "$key" 2>/dev/null || true)
    if [ -z "$pass" ]; then
        ui_error "$key isn't set in .env"
        return 1
    fi
    pass=${pass//\'/\'\'}
    found=$(pg_exec postgres "SELECT 1 FROM pg_roles WHERE rolname='$name'") || return 1
    if [ "$found" = 1 ]; then
        pg_exec postgres "ALTER ROLE $name WITH LOGIN REPLICATION PASSWORD '$pass'" >/dev/null
    else
        pg_exec postgres "CREATE ROLE $name WITH LOGIN REPLICATION PASSWORD '$pass'" >/dev/null
    fi
}

ensure_env_secret DEBEZIUM_DB_PASSWORD 24
ensure_env_secret KAFKA_UI_PASSWORD 16

# Debezium reads PostgreSQL's write-ahead log, which needs wal_level=logical.
# The postgres stack sets it, but a server installed before that only gets it
# when PostgreSQL restarts.
if [ "$(service_state ailab-postgres.service)" = running ]; then
    wal=$(pg_exec postgres "SHOW wal_level" 2>/dev/null || true)
    if [ "$wal" != logical ]; then
        ui_warning "PostgreSQL runs with wal_level=${wal:-unknown}. Debezium needs logical, which takes a restart of PostgreSQL."
        echo "  Apps using PostgreSQL lose their connections for a few seconds while it restarts."
        if ui_confirm "Restart PostgreSQL now (re-runs ./scripts/install-postgres.sh)?"; then
            "$SCRIPT_DIR/install-postgres.sh"
        else
            echo "  Later: ./scripts/install-postgres.sh. Debezium connectors fail until then."
        fi
    fi
    echo "Preparing the debezium role in PostgreSQL..."
    ensure_pg_replication_role debezium DEBEZIUM_DB_PASSWORD || exit 1
    # A connector that stops reading keeps WAL for its slot. Cap it, so a
    # forgotten slot is invalidated instead of filling the disk. This setting only
    # takes a reload, and ALTER SYSTEM keeps it in the data volume.
    if cap=$(streaming_slot_wal_cap); then
        if pg_exec postgres "ALTER SYSTEM SET max_slot_wal_keep_size = '$cap'" >/dev/null \
            && pg_exec postgres "SELECT pg_reload_conf()" >/dev/null; then
            echo "  max_slot_wal_keep_size = $cap"
        else
            ui_warning "Couldn't set max_slot_wal_keep_size in PostgreSQL."
        fi
    else
        ui_warning "POSTGRES_MAX_SLOT_WAL_KEEP_SIZE in .env isn't valid: use digits with MB or GB (10GB), or -1 for no cap."
        echo "  max_slot_wal_keep_size was left as it is."
    fi
elif is_local_stack postgres; then
    ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
    exit 1
else
    ui_warning "PostgreSQL runs on another server. There, run install-postgres.sh again (for wal_level=logical)"
    echo "  and create the role yourself: CREATE ROLE debezium WITH LOGIN REPLICATION PASSWORD '<DEBEZIUM_DB_PASSWORD from .env>'"
    echo "  Cap the WAL a slot may keep there too: ALTER SYSTEM SET max_slot_wal_keep_size = '10GB'; SELECT pg_reload_conf();"
fi

was_installed=false
is_stack_installed streaming && was_installed=true

echo "Staging stack files..."
stage_stack "streaming"
# Also writes kafka.env (the advertised address) and kafka-ui.env (the login).
copy_stack_config_files "streaming"

# Kafka runs as appuser (uid 1000) and writes its log segments into the volume.
ensure_stack_volumes "streaming"
engine run --rm --user root -v ailab-kafka-data:/v:Z "$HELPER_IMAGE" chown 1000:1000 /v

echo "Starting Kafka, Kafka Connect and Kafka UI..."
start_stack "streaming"
[ "$was_installed" = false ] || apply_stack "streaming"

echo "Waiting for Kafka and Kafka Connect (a minute or two on the first start)..."
for ctr in ailab-kafka ailab-kafka-connect ailab-kafka-ui; do
    wait_for_container "$ctr" 240 \
        || ui_warning "$ctr isn't healthy yet. Check: $(is_docker && echo "docker logs $ctr" || echo "journalctl --user -u $ctr.service")"
done

host=$(streaming_advertised_host)
echo
ui_success "Streaming installed"
echo "  Kafka:          ailab-kafka:29092 from containers on ailab-net, $host:9092 from anywhere else"
echo "  Kafka Connect:  http://$(probe_host):8083  (Debezium's connectors)"
echo "  Kafka UI:       http://$(probe_host):8086  (user admin, KAFKA_UI_PASSWORD in .env)"
echo "  Debezium role:  debezium, DEBEZIUM_DB_PASSWORD in .env"
echo "  Clients outside the server must reach $host. To change it, set KAFKA_ADVERTISED_HOST"
echo "  in .env and run this again."
echo "  Capturing a table: docs/stacks/streaming.md"
echo
print_status_hint "streaming"
refresh_dashboard_status
