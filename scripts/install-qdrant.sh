#!/usr/bin/env bash
# install-qdrant.sh — Install the Qdrant stack, a vector database.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "qdrant"

ui_header "Qdrant (vector database) Installer"

check_install_prereqs qdrant

# Every request needs this key, from JupyterLab, Airflow or your computer.
# Made once and kept: changing it breaks every client that has the old one.
ensure_env_secret QDRANT_API_KEY 24

was_installed=false
is_stack_installed qdrant && was_installed=true

echo "Staging stack files..."
stage_stack "qdrant"
# Writes qdrant.env (the API key) from .env.
copy_stack_config_files "qdrant"

ensure_stack_volumes "qdrant"
echo "Starting Qdrant..."
start_stack "qdrant"
[ "$was_installed" = false ] || apply_stack "qdrant"

echo "Waiting for Qdrant..."
wait_for_container ailab-qdrant 120 \
    || ui_warning "Qdrant isn't healthy yet. Check: $(is_docker && echo 'docker logs ailab-qdrant' || echo 'journalctl --user -u ailab-qdrant.service')"

echo
ui_success "Qdrant installed"
echo "  Web UI:  http://localhost:6333/dashboard  (paste QDRANT_API_KEY from .env when it asks)"
echo "  REST:    http://localhost:6333   gRPC: localhost:6334"
echo "  From JupyterLab on this server: http://ailab-qdrant:6333, key in QDRANT_API_KEY."
echo "  JupyterLab gets the key when its container is recreated (see docs/stacks/qdrant.md)."
echo
print_status_hint "qdrant"
refresh_dashboard_status
