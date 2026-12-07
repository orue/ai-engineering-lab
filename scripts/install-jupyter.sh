#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "jupyter"

ui_header "JupyterLab Installer"

check_install_prereqs jupyter

ensure_env_secret JUPYTER_TOKEN 24
ensure_env_value LITELLM_MASTER_KEY "sk-$(random_secret 24)"

# Where LiteLLM answers, from this container.
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LAB_OPENAI_BASE_URL \
    "LAB_OPENAI_BASE_URL=http://$(lab_endpoint llm ailab-litellm 4000 4000)/v1"
_write_key_line "$AI_ENGINEERING_LAB_ENV_FILE" LAB_OPENAI_API_KEY "LAB_OPENAI_API_KEY=$(get_env_value LITELLM_MASTER_KEY)"

# Object storage for the notebooks (ailab_storage.py reads the S3_* variables).
s3_sync_settings || exit 1
if stack_external object-storage; then
    s3_verify || exit 1
elif ! env_has S3_SECRET_ACCESS_KEY; then
    if is_local_stack object-storage; then
        ui_warning "Object storage isn't set up yet: install it, then run this again."
    else
        ui_warning "Object storage runs on another server: copy S3_ACCESS_KEY_ID and"
        echo "  S3_SECRET_ACCESS_KEY from its .env into this one, then run this again."
    fi
fi

was_installed=false
is_stack_installed jupyter && was_installed=true

echo "Staging stack files..."
stage_stack "jupyter"
copy_stack_config_files "jupyter"

use_gpu=off
if gpu_ready; then
    use_gpu=on
    echo "NVIDIA GPU found: JupyterLab will use it, with the CUDA build of PyTorch."
elif gpu_present; then
    ui_warning "An NVIDIA GPU is present but the container toolkit isn't set up: no PyTorch will be installed."
    echo "  $(gpu_setup_hint)"
fi
gpu_apply jupyter ailab-jupyter "$use_gpu"

# The volumes are created by the runtime owned by root; the notebook user
# (uid 1000, gid 100) has to be able to write to them.
ensure_stack_volumes "jupyter"
for vol in ailab-jupyter-work ailab-jupyter-packages; do
    engine run --rm --user root -v "$vol:/v:Z" "$HELPER_IMAGE" chown 1000:100 /v
done

echo "Starting JupyterLab..."
start_stack "jupyter"
# New definitions reach services that were already running.
[ "$was_installed" = false ] || apply_stack "jupyter"

echo "Waiting for JupyterLab..."
if ! wait_for_container ailab-jupyter 120; then
    ui_error "JupyterLab isn't healthy. Check: ./scripts/health.sh jupyter"
    exit 1
fi

echo "Installing the Python libraries (first run only takes a few minutes)..."
engine exec -i ailab-jupyter pip install --user --quiet -r /dev/stdin < "$PROJECT_DIR/assets/jupyter/requirements.txt"
if [ "$use_gpu" = on ]; then
    echo "Installing PyTorch (CUDA)..."
    engine exec ailab-jupyter pip install --user --quiet torch --index-url https://download.pytorch.org/whl/cu126
fi

volume_write_file ailab-jupyter-work quickstart.ipynb --if-missing < "$PROJECT_DIR/assets/jupyter/quickstart.ipynb"
engine run --rm --user root -v "ailab-jupyter-work:/v:Z" "$HELPER_IMAGE" chown 1000:100 /v/quickstart.ipynb

echo
ui_success "JupyterLab installed"
echo "  JupyterLab: http://localhost:8888  (token: JUPYTER_TOKEN in .env)"
echo "  Open work/quickstart.ipynb to talk to the model through LiteLLM."
echo
echo "  LAN access: replace 'localhost' with this server's IP (see docs/LAN-ACCESS.md)"
echo
print_status_hint "jupyter"
refresh_dashboard_status
