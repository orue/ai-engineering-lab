# shellcheck shell=bash
# vllm: in the catalog, no installer yet. Loaded by lib-ai-engineering-lab.sh.
# shellcheck disable=SC2034

# Catalog
STACK_STATUS["vllm"]=planned
STACK_NAMES["vllm"]="vLLM"
STACK_TIER["vllm"]=optional
STACK_RAM_MB["vllm"]=8000
STACK_PHASE["vllm"]="5-ai"
STACK_DEPENDS["vllm"]="llm"
STACK_ROLE["vllm"]=ai
STACK_SKILLS["vllm"]="gpu-serving,inference"
STACK_CLOUD_EQUIV["vllm"]="SageMaker endpoints"
STACK_DOCS_URL["vllm"]="https://docs.vllm.ai/"
STACK_SUMMARY["vllm"]="vLLM serves larger models on an NVIDIA GPU."

# Hardware requirements (lib-recommend.sh)
STACK_MIN_RAM_MB["vllm"]=8000
STACK_MIN_CPU["vllm"]=4
STACK_DISK_GB["vllm"]=30
STACK_ARCH["vllm"]=both
STACK_GPU["vllm"]=required
STACK_MIN_VRAM_GB["vllm"]=8
