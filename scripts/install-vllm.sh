#!/usr/bin/env bash
# install-vllm.sh — Install the vLLM stack, which serves larger models on an NVIDIA GPU.
set -euo pipefail
# cspell:words vllm

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
QUADLET_DIR="$HOME/.config/containers/systemd"

source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"
check_server_hint "vllm"

ui_header "vLLM (model server on the GPU) Installer"

check_install_prereqs vllm

# vLLM has no published port: LiteLLM reaches it by container name, so both
# run on this server.
if ! is_local_stack llm || [ "$(service_state ailab-litellm.service)" = not-installed ]; then
    ui_error "vLLM is served through the LLM gateway, which has to be on this server."
    echo "  Install it first (menu: Install a stack → LLM Gateway), then run this again."
    exit 1
fi

if ! gpu_present; then
    ui_error "vLLM needs an NVIDIA GPU with its driver (nvidia-smi doesn't see one)."
    exit 1
fi
if ! gpu_ready; then
    ui_error "The NVIDIA GPU is there, but $(is_docker && echo Docker || echo Podman) can't hand it to containers yet."
    echo "  $(gpu_setup_hint)"
    exit 1
fi

# VRAM of the largest GPU, from the server profile (docs/SERVER-SCAN.md), or
# straight from nvidia-smi when there is no profile.
ensure_server_profile 2>/dev/null || true
vram=$(server_profile_get gpu_vram_mb 2>/dev/null || true)
if ! [[ "$vram" =~ ^[0-9]+$ ]] || [ "$vram" -eq 0 ]; then
    vram=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | sort -n | tail -n1 | tr -d ' ')
fi
[[ "$vram" =~ ^[0-9]+$ ]] || vram=0
echo "GPU memory: ${vram} MB"
if [ "$vram" -lt 7500 ]; then
    ui_error "vLLM needs a GPU with at least ${STACK_MIN_VRAM_GB[vllm]} GB of memory. Ollama (in the LLM stack) runs smaller models."
    exit 1
fi

# The model: kept from .env on later runs; offered once, sized to the GPU.
if ! env_has VLLM_MODEL; then
    model=$(default_vllm_model "$vram")
    echo "The model is a Hugging Face id. Suggested for this GPU: $model"
    echo "  (other sizes: docs/stacks/vllm.md)"
    if [ -t 0 ]; then
        model=$(ui_input "Model" "$model") || exit 1
    fi
    [[ "$model" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || { ui_error "'$model' isn't a Hugging Face model id (owner/name)."; exit 1; }
    ensure_env_value VLLM_MODEL "$model"
fi
model=$(get_env_value VLLM_MODEL)

was_installed=false
is_stack_installed vllm && was_installed=true

echo "Staging stack files..."
stage_stack "vllm"
# Writes vllm.env from .env and copies vllm-serve.sh.
copy_stack_config_files "vllm"
gpu_apply vllm ailab-vllm on

ensure_stack_volumes "vllm"
echo "Starting vLLM with $model..."
start_stack "vllm"
[ "$was_installed" = false ] || apply_stack "vllm"

# Register the "vllm" model in LiteLLM (register_vllm_in_litellm adds it to the deployed
# config while vLLM is installed), then restart LiteLLM to read it.
copy_stack_config_files "llm"
service_ctl restart ailab-litellm.service || ui_warning "Couldn't restart LiteLLM; restart it to pick up the vllm model."

logs="$(is_docker && echo 'docker logs -f ailab-vllm' || echo 'journalctl --user -fu ailab-vllm.service')"
echo "Waiting for vLLM. The first start downloads the model (several GB) and can take a long time."
echo "  Follow it in another terminal: $logs"
if ! wait_for_container ailab-vllm 1800; then
    ui_warning "vLLM isn't healthy yet. It keeps going in the background; check: $logs"
fi

echo
ui_success "vLLM installed"
echo "  Model:   $model"
echo "  Call it through LiteLLM as model \"vllm\": http://localhost:4000/v1  (key: LITELLM_MASTER_KEY in .env)"
echo "  vLLM itself isn't published; only LiteLLM talks to it."
echo
echo "  Try it:"
echo "    curl http://localhost:4000/v1/chat/completions -H \"Authorization: Bearer \$(grep ^LITELLM_MASTER_KEY= ~/.config/containers/systemd/.env | cut -d= -f2)\" \\"
echo "      -H 'Content-Type: application/json' -d '{\"model\":\"vllm\",\"messages\":[{\"role\":\"user\",\"content\":\"Say hi\"}]}'"
echo
print_status_hint "vllm"
refresh_dashboard_status
