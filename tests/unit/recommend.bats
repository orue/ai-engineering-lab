#!/usr/bin/env bats
# The recommendation engine, from fixture server profiles.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# profile <cpus> <total MB> [key=value]... — an idle machine unless a key says otherwise.
profile() {
    local file="$BATS_TEST_TMPDIR/profile" cpus="$1" ram="$2"
    printf '%s\n' format=1 "cpus=$cpus" "ram_total_mb=$ram" "ram_available_mb=$ram" ram_lab_mb=0 \
        swap_mb=0 disk_free_storage_gb=500 arch=x86_64 os_supported=yes gpu=none stacks_installed= > "$file"
    shift 2
    local kv
    for kv in "$@"; do
        sed -i "/^${kv%%=*}=/d" "$file"
        echo "$kv" >> "$file"
    done
}

# The stacks with each verdict, one line per verdict, in catalog order.
verdicts() {
    lib 'recommend_stacks "$1" "${2:--}" "${3:-}"
        echo "lite=$REC_LITE small=$REC_TOO_SMALL"
        for v in installed elsewhere recommended fits not-recommended unsupported; do
            line=""
            for s in $(catalog_stacks); do
                [ "${REC_VERDICT[$s]}" != "$v" ] || line+=" $s"
            done
            [ -z "$line" ] || echo "$v:$line"
        done' "$BATS_TEST_TMPDIR/profile" "$@"
}

reason() { lib 'recommend_stacks "$1"; echo "${REC_REASON[$2]}"' "$BATS_TEST_TMPDIR/profile" "$1"; }

@test "every catalog stack has its requirements" {
    run lib 'for s in $(catalog_stacks); do
        for a in STACK_MIN_RAM_MB STACK_MIN_CPU STACK_DISK_GB STACK_ARCH STACK_GPU; do
            declare -n ref=$a; [ -n "${ref[$s]:-}" ] || echo "$a[$s] is missing"; unset -n ref
        done
        [ "${STACK_MIN_RAM_MB[$s]}" -le "${STACK_RAM_MB[$s]}" ] || echo "$s minimum above typical"
    done'
    assert_success
    assert_output ""
}

@test "1 vCPU / 1 GB: too small" {
    profile 1 960
    run verdicts
    assert_output 'lite=true small=true
fits: dashboard caddy-proxy
not-recommended: postgresql object-storage llm jupyter monitoring langfuse pipelines'
}

@test "2 vCPU / 4 GB: the data stacks, no model" {
    profile 2 3900
    run verdicts
    assert_output 'lite=true small=false
recommended: postgresql object-storage dashboard
fits: caddy-proxy
not-recommended: llm jupyter monitoring langfuse pipelines'
}

@test "4 vCPU / 8 GB: Tier 1 lite, without JupyterLab" {
    profile 4 7900
    run verdicts
    assert_output 'lite=true small=false
recommended: postgresql object-storage llm dashboard
fits: monitoring caddy-proxy
not-recommended: jupyter langfuse pipelines'
    run reason jupyter
    assert_output 'left out of Tier 1 lite'
}

@test "8 vCPU / 16 GB arm64: all of Tier 1" {
    profile 8 15900 arch=aarch64
    run verdicts
    assert_output 'lite=false small=false
recommended: postgresql object-storage llm jupyter dashboard
fits: monitoring caddy-proxy
not-recommended: langfuse pipelines'
}

@test "16 vCPU / 32 GB: Tier 1 next, then monitoring once it is installed" {
    profile 16 31900
    run verdicts
    assert_output 'lite=false small=false
recommended: postgresql object-storage llm jupyter dashboard
fits: monitoring caddy-proxy langfuse pipelines'
    run verdicts postgresql,object-storage,llm,jupyter,dashboard
    assert_output 'lite=false small=false
installed: postgresql object-storage llm jupyter dashboard
recommended: monitoring
fits: caddy-proxy langfuse pipelines'
}

@test "other workloads shrink the budget" {
    profile 16 31900 ram_available_mb=8000
    run verdicts
    assert_output_contains 'lite=true'
}

@test "one CPU rules out what needs two, and what depends on it" {
    profile 1 31900
    run reason llm
    assert_output 'needs 2 CPUs, this server has 1'
    run reason jupyter
    assert_output 'needs LLM gateway (Ollama + LiteLLM): needs 2 CPUs, this server has 1'
}

@test "little disk rules stacks out" {
    profile 16 31900 disk_free_storage_gb=14
    run reason llm
    assert_output_contains 'GB of disk'
}

@test "swap is suggested only when the minimum would fit and there is none" {
    profile 4 5400
    run reason llm
    assert_output_contains 'adding swap would let it run'
    profile 4 5400 swap_mb=4096
    run reason llm
    refute_output_contains 'swap'
}

@test "an unsupported OS or architecture supports nothing" {
    profile 16 31900 os_supported=no
    run verdicts
    assert_output 'lite=false small=true
unsupported: postgresql object-storage llm jupyter dashboard monitoring caddy-proxy langfuse pipelines'
    profile 16 31900 arch=riscv64
    run reason postgresql
    assert_output "this CPU architecture isn't supported"
}

@test "stacks on another server satisfy dependencies and use no RAM" {
    profile 4 10000
    run verdicts - postgresql,object-storage
    assert_output_contains 'elsewhere: postgresql object-storage'
    assert_output_contains 'recommended: llm jupyter dashboard'
}

@test "a profile without RAM gives no answer" {
    profile 4 unknown
    run lib 'recommend_stacks "$1"' "$BATS_TEST_TMPDIR/profile"
    assert_failure
}

@test "RAM needed for a sum is the smallest machine whose budget holds it" {
    run lib 'for sum in 1000 4350 8850 30000; do
        total=$(rec_ram_needed_mb "$sum")
        for t in "$total" $((total - 2)); do
            reserve=$((t / 10)); [ "$reserve" -ge 768 ] || reserve=768; [ "$reserve" -le 2048 ] || reserve=2048
            echo -n "$(( (t - reserve) * 85 / 100 >= sum )) "
        done
        echo
    done'
    assert_output $'1 0 \n1 0 \n1 0 \n1 0 '
}

@test "the default model suits the machine" {
    model() {
        lib 'ensure_server_profile() { :; }; AI_ENGINEERING_LAB_PROFILE="$1"; default_ollama_model' "$BATS_TEST_TMPDIR/profile"
    }
    profile 4 7900
    run model
    assert_output llama3.2:1b
    profile 8 15900
    run model
    assert_output llama3.2:3b
    profile 8 31900 gpu=nvidia gpu_toolkit=yes gpu_vram_mb=24564
    run model
    assert_output llama3.1:8b
    profile 8 31900 gpu=nvidia gpu_toolkit=no gpu_vram_mb=24564
    run model
    assert_output llama3.2:3b
}

@test "pre-selection is what is recommended, never the optional stacks" {
    profile 16 31900
    run lib 'ensure_server_profile() { :; }; AI_ENGINEERING_LAB_PROFILE="$1"
        stacks_preselected | tr "\n" " "; echo
        stacks_preselected postgresql,object-storage,llm,jupyter,dashboard | tr "\n" " "' "$BATS_TEST_TMPDIR/profile"
    assert_success
    assert_output $'postgresql object-storage llm jupyter dashboard \nmonitoring '
}

@test "without a profile, pre-selection falls back to Tier 1" {
    run lib 'ensure_server_profile() { :; }; stacks_preselected | tr "\n" " "'
    assert_success
    assert_output "postgresql object-storage llm jupyter dashboard "
}
