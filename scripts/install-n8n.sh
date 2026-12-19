#!/usr/bin/env bash
# install-n8n.sh — Install the n8n stack, visual workflow automation.
set -euo pipefail
# cspell:words timedatectl

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "n8n"

ui_header "n8n (workflow automation) Installer"

check_install_prereqs n8n

# n8n keeps its workflows, credentials and executions in PostgreSQL.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'n8n' database and role there yourself,"
    echo "  using N8N_DB_PASSWORD from .env."
fi

# Made once and kept: a new encryption key makes the stored credentials
# unreadable.
ensure_env_secret N8N_DB_PASSWORD 24
ensure_env_secret N8N_ENCRYPTION_KEY 32
env_has N8N_URL || ensure_env_value N8N_URL "http://localhost:5678"
# Schedules run in this timezone; the server's own by default.
if ! env_has N8N_TIMEZONE; then
    tz=$(timedatectl show -p Timezone --value 2>/dev/null || true)
    ensure_env_value N8N_TIMEZONE "${tz:-UTC}"
fi

if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the n8n database..."
    ensure_pg_database n8n N8N_DB_PASSWORD || exit 1
fi

was_installed=false
is_stack_installed n8n && was_installed=true

echo "Staging stack files..."
stage_stack "n8n"
# Also writes n8n.env from .env.
copy_stack_config_files "n8n"

# n8n runs as node (uid 1000) and writes its settings file into the volume.
ensure_stack_volumes "n8n"
engine run --rm --user root -v ailab-n8n-data:/v:Z "$HELPER_IMAGE" chown 1000:1000 /v

echo "Starting n8n..."
start_stack "n8n"
[ "$was_installed" = false ] || apply_stack "n8n"

echo "Waiting for n8n (the first start sets up the database; this can take a minute or two)..."
wait_for_container ailab-n8n 300 \
    || ui_warning "n8n isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-n8n' || echo 'journalctl --user -u ailab-n8n.service')"

echo
ui_success "n8n installed"
echo "  n8n:       $(get_env_value N8N_URL)  (make the owner account on your first visit)"
if is_stack_installed llm || ! is_local_stack llm; then
    echo "  LLMs:      an OpenAI credential with base URL http://$(lab_endpoint llm ailab-litellm 4000 4000)/v1"
    echo "             and LITELLM_MASTER_KEY from .env as the API key."
fi
echo "  Keep N8N_ENCRYPTION_KEY in .env safe: without it the saved credentials can't be read."
echo "  On a LAN, set N8N_URL in .env to the server's address and run this again."
echo
print_status_hint "n8n"
refresh_dashboard_status
