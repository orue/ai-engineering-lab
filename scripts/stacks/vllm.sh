# shellcheck shell=bash
# vllm: serves one model on the NVIDIA GPU with vLLM, behind the LLM stack's
# LiteLLM gateway (model name "vllm"). Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034
# cspell:words vllm Qwen AWQ hosted_vllm

# Catalog
STACK_STATUS["vllm"]=available
STACK_NAMES["vllm"]="vLLM"
STACK_RAM_MB["vllm"]=8000
STACK_PHASE["vllm"]="5-ai"
STACK_DEPENDS["vllm"]="llm"
STACK_ROLE["vllm"]=ai
STACK_SKILLS["vllm"]="gpu-serving,inference"
STACK_CLOUD_EQUIV["vllm"]="SageMaker endpoints"
STACK_DOCS_URL["vllm"]="https://docs.vllm.ai/"
STACK_SUMMARY["vllm"]="vLLM serves larger models on an NVIDIA GPU."

# Hardware requirements (lib-recommend.sh). The image has amd64 and arm64.
STACK_MIN_RAM_MB["vllm"]=8000
STACK_MIN_CPU["vllm"]=4
STACK_DISK_GB["vllm"]=30
STACK_ARCH["vllm"]=both
STACK_GPU["vllm"]=required
STACK_MIN_VRAM_GB["vllm"]=8

# Install
STACK_DESCRIPTIONS["vllm"]="A model on the NVIDIA GPU, served through LiteLLM"
STACK_SERVICES["vllm"]="ailab-vllm.service"
STACK_QUADLETS["vllm"]="ailab-vllm.container,ailab-vllm-cache.volume,ailab-vllm.network"
STACK_VOLUMES["vllm"]="ailab-vllm-cache"
# Networks the stack owns (its compose files' non-external "name:" values; never ailab-net).
STACK_NETWORKS["vllm"]="ailab-vllm"
STACK_IMAGES["vllm"]="docker.io/vllm/vllm-openai:v0.35.0"
STACK_SCRIPTS["vllm"]="install-vllm.sh"
STACK_CONFIG_FILES["vllm"]="vllm.env,vllm-serve.sh"
# No published port: only LiteLLM calls it, over ailab-net on the same server.
SERVICE_INFO["ailab-vllm.service"]="vLLM::none"

# The model install-vllm.sh offers for a GPU with <VRAM in MB>: the largest
# 4-bit (AWQ) Qwen2.5 Instruct that leaves room for an 8k context.
# 8 GB cards report about 8188 MB, so the steps sit a little under each size.
default_vllm_model() {
    local vram="${1:-0}"
    [[ "$vram" =~ ^[0-9]+$ ]] || vram=0
    if [ "$vram" -ge 31000 ]; then echo Qwen/Qwen2.5-32B-Instruct-AWQ
    elif [ "$vram" -ge 15500 ]; then echo Qwen/Qwen2.5-14B-Instruct-AWQ
    elif [ "$vram" -ge 11500 ]; then echo Qwen/Qwen2.5-7B-Instruct-AWQ
    else echo Qwen/Qwen2.5-3B-Instruct-AWQ
    fi
}

# vllm.env, in <dir>: what the container reads, made from .env on every
# install and update (the shipped file is empty). Edit .env, not this file.
# Only vLLM's own settings go in, not the rest of .env.
write_vllm_env() {
    local f="$1/vllm.env" g=get_env_value
    env_has VLLM_MODEL || { : > "$f"; return 0; }  # not set up yet: install-vllm.sh does it
    {
        echo "# Written by ai-engineering-lab from .env; edit .env, not this file."
        echo "VLLM_MODEL=$($g VLLM_MODEL)"
        echo "VLLM_MAX_MODEL_LEN=$($g VLLM_MAX_MODEL_LEN 2>/dev/null || echo 8192)"
        echo "VLLM_GPU_MEMORY_UTILIZATION=$($g VLLM_GPU_MEMORY_UTILIZATION 2>/dev/null || echo 0.90)"
        echo "VLLM_EXTRA_ARGS=$($g VLLM_EXTRA_ARGS 2>/dev/null || true)"
        # Gated models (Llama, Gemma) need a Hugging Face token.
        echo "HF_TOKEN=$($g HF_TOKEN 2>/dev/null || true)"
        echo "VLLM_NO_USAGE_STATS=1"
        echo "DO_NOT_TRACK=1"
    } > "$f.new"
    chmod 600 "$f.new"
    mv -f "$f.new" "$f"
}

# LiteLLM's "vllm" model, appended to the deployed litellm-config.yaml while
# vLLM is installed on this server. copy_stack_config_files runs it whenever the
# llm stack's config is copied (install and update), so the shipped file copied
# over the deployed one keeps the entry. vLLM serves under the fixed name "vllm",
# so the entry doesn't change with the model.
register_vllm_in_litellm() {
    local f="$1"
    [ -f "$f" ] || return 0
    grep -q 'model_name: vllm$' "$f" && return 0
    env_has VLLM_MODEL || return 0
    is_stack_installed vllm 2>/dev/null || return 0
    local entry
    entry=$'  - model_name: vllm\n    litellm_params:\n      model: hosted_vllm/vllm\n      api_base: http://ailab-vllm:8000/v1\n'
    # Into model_list, which the shipped file ends with a blank line before
    # general_settings.
    awk -v entry="$entry" '
        /^general_settings:/ && !done { printf "%s\n", entry; done = 1 }
        { print }
    ' "$f" > "$f.new" && mv -f "$f.new" "$f"
}
