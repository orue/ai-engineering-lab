#!/usr/bin/env bats
# The vllm stack file (scripts/stacks/vllm.sh): where it sits in the lab, the
# model it suggests per GPU size, vllm.env, and the "vllm" model it adds to
# LiteLLM's deployed config.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    rootless_docker_host
    OUT="$(compose_dir)/vllm"
    export OUT
    mkdir -p "$OUT"
}

@test "vllm is installable after the LLM gateway, needs a GPU, and publishes nothing" {
    run lib 'echo "order: ${STACK_ORDER[*]}"
        echo "deps: ${STACK_DEPENDS[vllm]}"
        echo "gpu: ${STACK_GPU[vllm]} ${STACK_MIN_VRAM_GB[vllm]}"
        echo "info: ${SERVICE_INFO[ailab-vllm.service]}"
        echo "ufw: ${SERVICE_UFW_PORTS[ailab-vllm.service]:-none}"'
    assert_success
    [[ "$output" == *"order: "*"llm "*"vllm "*"dashboard "* ]] || _fail "order: $output"
    assert_output_contains "deps: llm"
    assert_output_contains "gpu: required 8"
    assert_output_contains "info: vLLM::none"
    assert_output_contains "ufw: none"
}

@test "the suggested model grows with the GPU's memory" {
    run lib 'for v in 0 junk 8188 12288 16376 24564 49140; do echo "$v $(default_vllm_model "$v")"; done'
    assert_success
    assert_output_contains "0 Qwen/Qwen2.5-3B-Instruct-AWQ"
    assert_output_contains "junk Qwen/Qwen2.5-3B-Instruct-AWQ"
    assert_output_contains "8188 Qwen/Qwen2.5-3B-Instruct-AWQ"
    assert_output_contains "12288 Qwen/Qwen2.5-7B-Instruct-AWQ"
    assert_output_contains "16376 Qwen/Qwen2.5-14B-Instruct-AWQ"
    assert_output_contains "24564 Qwen/Qwen2.5-14B-Instruct-AWQ"
    assert_output_contains "49140 Qwen/Qwen2.5-32B-Instruct-AWQ"
}

@test "vllm.env stays empty before the installer picks a model" {
    run lib 'copy_stack_config_files vllm'
    assert_success
    [ ! -s "$OUT/vllm.env" ]
    [ -f "$OUT/vllm-serve.sh" ]
}

@test "vllm.env has only vLLM's settings from .env, kept private" {
    cat >> "$(env_file)" <<'ENV'
VLLM_MODEL=Qwen/Qwen2.5-7B-Instruct-AWQ
VLLM_MAX_MODEL_LEN=4096
HF_TOKEN=hf_test
LITELLM_MASTER_KEY=sk-secret
ENV
    run lib 'copy_stack_config_files vllm'
    assert_success
    local f="$OUT/vllm.env"
    assert_equal "$(stat -c %a "$f")" 600
    assert_file_contains "$f" "VLLM_MODEL=Qwen/Qwen2.5-7B-Instruct-AWQ"
    assert_file_contains "$f" "VLLM_MAX_MODEL_LEN=4096"
    assert_file_contains "$f" "VLLM_GPU_MEMORY_UTILIZATION=0.90"
    assert_file_contains "$f" "HF_TOKEN=hf_test"
    ! grep -q LITELLM_MASTER_KEY "$f" || _fail "vllm.env got the rest of .env"
}

@test "LiteLLM gets the vllm model only while vLLM is installed, and only once" {
    echo "VLLM_MODEL=Qwen/Qwen2.5-7B-Instruct-AWQ" >> "$(env_file)"
    local f
    f="$(compose_dir)/llm/litellm-config.yaml"
    mkdir -p "$(dirname "$f")"

    run lib 'is_stack_installed() { return 1; }; copy_stack_config_files llm'
    assert_success
    ! grep -q 'model_name: vllm' "$f" || _fail "added while vLLM isn't installed"

    run lib 'is_stack_installed() { [ "$1" = vllm ]; }
        copy_stack_config_files llm; copy_stack_config_files llm'
    assert_success
    assert_equal "$(grep -c 'model_name: vllm$' "$f")" 1
    assert_file_contains "$f" "model: hosted_vllm/vllm"
    assert_file_contains "$f" "api_base: http://ailab-vllm:8000/v1"
    # Still inside model_list, before general_settings.
    [ "$(grep -n 'model_name: vllm' "$f" | cut -d: -f1)" -lt "$(grep -n '^general_settings:' "$f" | cut -d: -f1)" ]
}
