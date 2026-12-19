#!/usr/bin/env bash
# install-open-webui.sh — Install the Open WebUI stack, a chat interface for the models behind the gateway.
set -euo pipefail
# cspell:words webui

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "open-webui"

ui_header "Open WebUI Installer"

check_install_prereqs open-webui

# Open WebUI talks to the models through LiteLLM, with its master key.
if is_local_stack llm; then
    if [ "$(service_state ailab-litellm.service)" != "running" ]; then
        ui_error "The LLM gateway isn't running. Install it first (menu: Install a stack → LLM), then run this again."
        exit 1
    fi
elif ! env_has LITELLM_MASTER_KEY; then
    ui_error "The LLM gateway runs on another server: copy LITELLM_MASTER_KEY from its .env"
    echo "  into this one, then run this again."
    exit 1
fi

# Made once and kept: a new one signs everyone out.
ensure_env_secret WEBUI_SECRET_KEY 32

was_installed=false
is_stack_installed open-webui && was_installed=true

echo "Staging stack files..."
stage_stack "open-webui"
# Also writes open-webui.env from .env.
copy_stack_config_files "open-webui"

ensure_stack_volumes "open-webui"
echo "Starting Open WebUI (the first start pulls an image of about 4 GB)..."
start_stack "open-webui"
[ "$was_installed" = false ] || apply_stack "open-webui"

echo "Waiting for Open WebUI..."
wait_for_container ailab-open-webui 300 \
    || ui_warning "Open WebUI isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-open-webui' || echo 'journalctl --user -u ailab-open-webui.service')"

echo
ui_success "Open WebUI installed"
echo "  Open WebUI: http://localhost:8080"
echo "  The first account you create there becomes the admin. Create it now."
echo "  Models:     those LiteLLM serves; 'default' is the one in OLLAMA_DEFAULT_MODEL."
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "open-webui"
refresh_dashboard_status
