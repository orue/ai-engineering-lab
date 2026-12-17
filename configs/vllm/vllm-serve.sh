#!/bin/sh
# Starts vLLM's OpenAI-compatible server inside ailab-vllm. The settings come
# from vllm.env, which the lab writes from .env (VLLM_MODEL, ...). LiteLLM calls
# it as "vllm", whatever the model is, so changing the model needs no change there.
set -eu
# VLLM_EXTRA_ARGS is split into words on purpose (extra vllm serve flags).
# shellcheck disable=SC2086
exec vllm serve "${VLLM_MODEL:?VLLM_MODEL is not set in .env}" \
    --served-model-name vllm \
    --host 0.0.0.0 --port 8000 \
    --max-model-len "${VLLM_MAX_MODEL_LEN:-8192}" \
    --gpu-memory-utilization "${VLLM_GPU_MEMORY_UTILIZATION:-0.90}" \
    ${VLLM_EXTRA_ARGS:-}
