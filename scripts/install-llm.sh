#!/usr/bin/env bash
# install-llm.sh — Install the LLM stack (Ollama and the LiteLLM gateway), pull a model and register it.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "llm"

ui_header "LLM Gateway (Ollama + LiteLLM) Installer"

check_install_prereqs llm

# LiteLLM keeps its own database in PostgreSQL, so PostgreSQL has to be here.
if [ "$(service_state ailab-postgres.service)" != "running" ]; then
    if is_local_stack postgres; then
        ui_error "PostgreSQL isn't running. Install it first (menu: Install a stack → PostgreSQL), then run this again."
        exit 1
    fi
    ui_warning "PostgreSQL runs on another server: create the 'litellm' database and role there yourself,"
    echo "  then set LITELLM_DATABASE_URL in .env."
fi

# The default model suits the machine (see docs/SERVER-SCAN.md); a value in .env wins.
get_env_value OLLAMA_DEFAULT_MODEL >/dev/null 2>&1 \
    || ensure_env_value OLLAMA_DEFAULT_MODEL "$(default_ollama_model)"
ensure_env_value LITELLM_MASTER_KEY "sk-$(random_secret 24)"
ensure_env_secret LITELLM_DB_PASSWORD 24
model=$(get_env_value OLLAMA_DEFAULT_MODEL)

# Derived settings are rewritten on every run so they follow OLLAMA_DEFAULT_MODEL
# and where PostgreSQL is. In single-server mode a POSTGRES_HOST you set to
# another machine wins; the server list decides in multi-server mode.
pg_host=$(get_env_value POSTGRES_HOST 2>/dev/null || true)
load_config 2>/dev/null || true
case "${DEPLOYMENT_MODE:-single}:$pg_host" in
    multi:* | *: | *:localhost | *:127.0.0.1 | *:host.containers.internal)
        pg_addr=$(lab_endpoint postgres ailab-postgres 5432 5432) ;;
    *) pg_addr="$pg_host:5432" ;;
esac
dbpass=$(get_env_value LITELLM_DB_PASSWORD)
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LITELLM_DEFAULT_MODEL "LITELLM_DEFAULT_MODEL=ollama_chat/$model"
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LITELLM_DATABASE_URL \
    "LITELLM_DATABASE_URL=postgresql://litellm:${dbpass}@${pg_addr}/litellm"

was_installed=false
is_stack_installed llm && was_installed=true

echo "Staging stack files..."
stage_stack "llm"
copy_stack_config_files "llm"

if gpu_ready; then
    echo "NVIDIA GPU found: Ollama will use it."
    gpu_apply llm ailab-ollama on
else
    gpu_apply llm ailab-ollama off
    if gpu_present; then
        ui_warning "An NVIDIA GPU is present but the container toolkit isn't set up: Ollama will run on the CPU."
        echo "  $(gpu_setup_hint)"
    fi
fi

# The litellm database and role, once. The password follows .env on every run.
if [ "$(service_state ailab-postgres.service)" = "running" ]; then
    echo "Preparing the LiteLLM database..."
    if [ "$(pg_exec postgres "SELECT 1 FROM pg_roles WHERE rolname='litellm'")" = "1" ]; then
        pg_exec postgres "ALTER ROLE litellm WITH LOGIN PASSWORD '$dbpass'" >/dev/null
    else
        pg_exec postgres "CREATE ROLE litellm WITH LOGIN PASSWORD '$dbpass'" >/dev/null
    fi
    if [ "$(pg_exec postgres "SELECT 1 FROM pg_database WHERE datname='litellm'")" != "1" ]; then
        pg_exec postgres "CREATE DATABASE litellm OWNER litellm" >/dev/null
    fi
fi

ensure_stack_volumes "llm"
echo "Starting Ollama + LiteLLM..."
start_stack "llm"
[ "$was_installed" = false ] || apply_stack "llm"

echo "Waiting for Ollama..."
if wait_for_container ailab-ollama 120; then
    # Capture first: grep -q exits at the first match and the writers would get SIGPIPE.
    installed_models=$(engine exec ailab-ollama ollama list 2>/dev/null | awk 'NR > 1 { print $1 }') || installed_models=""
    if grep -qx "$model" <<< "$installed_models"; then
        echo "Model $model is already there."
    else
        echo "Pulling $model (one time; this can take a few minutes)..."
        engine exec ailab-ollama ollama pull "$model" \
            || ui_warning "Couldn't pull $model. Retry: ./scripts/install-llm.sh"
    fi
else
    ui_warning "Ollama isn't healthy yet, so $model wasn't pulled. Run this installer again once it is."
fi

echo
ui_success "LLM gateway installed"
echo "  LiteLLM API: http://localhost:4000/v1  (model: default = $model)"
echo "  API key:     LITELLM_MASTER_KEY in .env"
echo "  Ollama is internal on purpose: apps call LiteLLM."
echo
echo "  Try it:"
echo "    curl http://localhost:4000/v1/chat/completions -H \"Authorization: Bearer \$(grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env | cut -d= -f2)\" \\"
echo "      -H 'Content-Type: application/json' -d '{\"model\":\"default\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hi\"}]}'"
echo
print_status_hint "llm"
refresh_dashboard_status
