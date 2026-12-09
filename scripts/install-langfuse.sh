#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "langfuse"

ui_header "Langfuse (LLM observability) Installer"

check_install_prereqs langfuse

# Langfuse keeps its data in PostgreSQL (metadata), ClickHouse (traces),
# Valkey (queue) and object storage (raw events), so those have to be here.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'langfuse' database and role there yourself,"
    echo "  using LANGFUSE_DB_PASSWORD from .env."
fi
s3_sync_settings || exit 1
if stack_external object-storage; then
    s3_verify || exit 1
elif ! env_has S3_SECRET_ACCESS_KEY; then
    ui_error "Object storage isn't set up (no S3 keys in .env). Install it first, then run this again."
    exit 1
fi

# Made once and kept: changing the salt or the encryption key later makes the
# stored data unreadable.
ensure_env_secret LANGFUSE_DB_PASSWORD 24
ensure_env_secret LANGFUSE_CLICKHOUSE_PASSWORD 24
ensure_env_secret LANGFUSE_NEXTAUTH_SECRET 32
ensure_env_secret LANGFUSE_SALT 32
ensure_env_secret LANGFUSE_ENCRYPTION_KEY 32
ensure_env_secret LANGFUSE_ADMIN_PASSWORD 16
env_has LANGFUSE_PUBLIC_KEY || ensure_env_value LANGFUSE_PUBLIC_KEY "pk-lf-$(random_secret 16)"
env_has LANGFUSE_SECRET_KEY || ensure_env_value LANGFUSE_SECRET_KEY "sk-lf-$(random_secret 16)"
env_has LANGFUSE_URL || ensure_env_value LANGFUSE_URL "http://localhost:3001"
# Where LiteLLM reaches Langfuse from its container.
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LANGFUSE_HOST \
    "LANGFUSE_HOST=http://$(lab_endpoint langfuse ailab-langfuse-web 3000 3001)"

dbpass=$(get_env_value LANGFUSE_DB_PASSWORD)
if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the Langfuse database..."
    if [ "$(pg_exec postgres "SELECT 1 FROM pg_roles WHERE rolname='langfuse'")" = "1" ]; then
        pg_exec postgres "ALTER ROLE langfuse WITH LOGIN PASSWORD '$dbpass'" >/dev/null
    else
        pg_exec postgres "CREATE ROLE langfuse WITH LOGIN PASSWORD '$dbpass'" >/dev/null
    fi
    if [ "$(pg_exec postgres "SELECT 1 FROM pg_database WHERE datname='langfuse'")" != "1" ]; then
        pg_exec postgres "CREATE DATABASE langfuse OWNER langfuse" >/dev/null
    fi
fi

was_installed=false
is_stack_installed langfuse && was_installed=true

echo "Staging stack files..."
stage_stack "langfuse"
# Also writes langfuse.env from .env.
copy_stack_config_files "langfuse"

ensure_stack_volumes "langfuse"
echo "Starting ClickHouse, Valkey and Langfuse..."
start_stack "langfuse"
[ "$was_installed" = false ] || apply_stack "langfuse"

echo "Waiting for Langfuse (the first start runs database migrations; this can take a few minutes)..."
wait_for_container ailab-langfuse-web 300 \
    || ui_warning "Langfuse isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-langfuse-web' || echo 'journalctl --user -u ailab-langfuse-web.service')"

# LiteLLM sends its traces here once it has the project keys and the callback.
if is_local_stack llm && is_stack_installed llm; then
    echo "Pointing LiteLLM at Langfuse..."
    stage_stack "llm"
    copy_stack_config_files "llm"
    apply_stack "llm"
elif ! is_local_stack llm; then
    ui_warning "The LLM gateway runs on another server: copy LANGFUSE_PUBLIC_KEY, LANGFUSE_SECRET_KEY and"
    echo "  LANGFUSE_HOST from this .env into its .env and run ./scripts/install-llm.sh there."
fi

echo
ui_success "Langfuse installed"
echo "  Langfuse:  $(get_env_value LANGFUSE_URL)  (user admin@ailab.local, password LANGFUSE_ADMIN_PASSWORD in .env)"
echo "  Project:   ai-lab, keys LANGFUSE_PUBLIC_KEY and LANGFUSE_SECRET_KEY in .env"
echo "  Traces:    every call through LiteLLM shows up in the ai-lab project."
echo "  On a LAN, set LANGFUSE_URL in .env to the server's address and run this again."
echo
print_status_hint "langfuse"
refresh_dashboard_status
