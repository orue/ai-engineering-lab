#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "pipelines"

ui_header "Pipelines (Airflow + dbt) Installer"

check_install_prereqs pipelines

# Airflow keeps its metadata in PostgreSQL, and the pipelines write to a "lab"
# database there, so PostgreSQL has to be here.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'airflow' and 'lab' databases and roles there yourself,"
    echo "  using PIPELINES_DB_PASSWORD and LAB_DB_PASSWORD from .env (the 'lab' one needs the vector extension)."
fi

# Made once and kept: a new Fernet key makes stored connections unreadable.
ensure_env_secret PIPELINES_DB_PASSWORD 24
ensure_env_secret LAB_DB_PASSWORD 24
ensure_env_secret AIRFLOW_JWT_SECRET 32
ensure_env_secret AIRFLOW_ADMIN_PASSWORD 16
env_has AIRFLOW_FERNET_KEY || ensure_env_value AIRFLOW_FERNET_KEY "$(head -c 32 /dev/urandom | base64 | tr '+/' '-_')"
env_has PIPELINES_URL || ensure_env_value PIPELINES_URL "http://localhost:8085"
ensure_env_value LITELLM_MASTER_KEY "sk-$(random_secret 24)"

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Airflow and lab databases..."
    for pair in "airflow:$(get_env_value PIPELINES_DB_PASSWORD)" "lab:$(get_env_value LAB_DB_PASSWORD)"; do
        name=${pair%%:*} pass=${pair#*:}
        if [ "$(pg_exec postgres "SELECT 1 FROM pg_roles WHERE rolname='$name'")" = "1" ]; then
            pg_exec postgres "ALTER ROLE $name WITH LOGIN PASSWORD '$pass'" >/dev/null
        else
            pg_exec postgres "CREATE ROLE $name WITH LOGIN PASSWORD '$pass'" >/dev/null
        fi
        if [ "$(pg_exec postgres "SELECT 1 FROM pg_database WHERE datname='$name'")" != "1" ]; then
            pg_exec postgres "CREATE DATABASE $name OWNER $name" >/dev/null
        fi
    done
    # Embeddings from the starter pipeline go into pgvector.
    pg_exec lab "CREATE EXTENSION IF NOT EXISTS vector" >/dev/null
fi

was_installed=false
is_stack_installed pipelines && was_installed=true

build_stack_image pipelines || { ui_error "The image build failed; see above."; exit 1; }

echo "Staging stack files..."
stage_stack "pipelines"
# Also writes pipelines.env and airflow-passwords.json from .env.
copy_stack_config_files "pipelines"

# Airflow runs as uid 50000 (group 0); the volumes are created owned by root.
ensure_stack_volumes "pipelines"
for v in ailab-airflow-dags ailab-airflow-logs; do
    engine run --rm --user root -v "$v:/v:Z" "$HELPER_IMAGE" chown 50000:0 /v
done

echo "Starting Airflow..."
start_stack "pipelines"
[ "$was_installed" = false ] || apply_stack "pipelines"

echo "Waiting for Airflow (the first start migrates the database; this can take a few minutes)..."
wait_for_container ailab-airflow-api 300 \
    || ui_warning "Airflow isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-airflow-api' || echo 'journalctl --user -u ailab-airflow-api.service')"

echo
ui_success "Pipelines installed"
echo "  Airflow:   $(get_env_value PIPELINES_URL)  (user admin, password AIRFLOW_ADMIN_PASSWORD in .env)"
echo "  DAGs:      the ailab-airflow-dags volume; a starter pipeline is in examples/starter-pipeline/"
echo "  Data:      the 'lab' database in PostgreSQL (role lab, LAB_DB_PASSWORD in .env), with pgvector"
echo "  On a LAN, set PIPELINES_URL in .env to the server's address and run this again."
echo
print_status_hint "pipelines"
refresh_dashboard_status
