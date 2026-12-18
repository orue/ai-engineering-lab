#!/usr/bin/env bats
# The recommendation engine, from fixture server profiles.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; fixture_stack_files; }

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
        for v in installed elsewhere fits over unsupported; do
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

@test "1 vCPU / 1 GB: only the smallest stack fits" {
    profile 1 960
    run verdicts
    assert_output 'fits: dashboard
over: postgres object-storage llm jupyter langfuse pipelines monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant forgejo mlflow zenml
unsupported: vllm'
}

@test "2 vCPU / 4 GB: the data stacks, no model" {
    profile 2 3900
    run verdicts
    assert_output 'fits: object-storage dashboard monitoring monitoring-agent mongodb qdrant forgejo zenml
over: postgres llm jupyter langfuse pipelines metabase n8n lakehouse streaming open-webui mlflow
unsupported: vllm'
}

@test "8 vCPU / 16 GB arm64" {
    profile 8 15900 arch=aarch64
    run verdicts
    assert_output 'fits: postgres object-storage llm jupyter langfuse pipelines dashboard monitoring monitoring-agent metabase mongodb n8n streaming open-webui qdrant forgejo mlflow zenml
over: lakehouse
unsupported: vllm'
}

@test "16 vCPU / 32 GB, with and without stacks installed" {
    profile 16 31900
    run verdicts
    assert_output 'fits: postgres object-storage llm jupyter langfuse pipelines dashboard monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant forgejo mlflow zenml
unsupported: vllm'
    run verdicts postgres,object-storage,llm,jupyter,dashboard
    assert_output 'installed: postgres object-storage llm jupyter dashboard
fits: langfuse pipelines monitoring monitoring-agent metabase mongodb n8n streaming open-webui qdrant forgejo mlflow zenml
over: lakehouse
unsupported: vllm'
}

@test "other workloads shrink the budget" {
    profile 16 31900
    run lib 'recommend_stacks "$1"; echo "$REC_BUDGET_MB"' "$BATS_TEST_TMPDIR/profile"
    local full=$output
    profile 16 31900 ram_available_mb=8000
    run lib 'recommend_stacks "$1"; echo "$REC_BUDGET_MB"' "$BATS_TEST_TMPDIR/profile"
    [ "$output" -lt "$full" ]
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
    profile 4 5600
    run reason llm
    assert_output_contains 'adding swap would let it run'
    profile 4 5600 swap_mb=4096
    run reason llm
    refute_output_contains 'swap'
}

@test "an unsupported OS or architecture supports nothing" {
    profile 16 31900 os_supported=no
    run verdicts
    assert_output 'unsupported: postgres object-storage llm jupyter langfuse pipelines dashboard monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant vllm forgejo mlflow zenml'
    profile 16 31900 arch=riscv64
    run reason postgres
    assert_output "this CPU architecture isn't supported"
}

@test "stacks on another server satisfy dependencies and use no RAM" {
    profile 4 12000
    run verdicts - postgres,object-storage
    assert_output_contains 'elsewhere: postgres object-storage'
    assert_output_contains 'fits: llm jupyter'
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
    assert_output qwen3:1.7b
    profile 8 15900
    run model
    assert_output qwen3:4b-instruct-2507-q4_K_M
    profile 8 31900 gpu=nvidia gpu_toolkit=yes gpu_vram_mb=24564
    run model
    assert_output qwen3.5:4b-q4_K_M
    profile 8 31900 gpu=nvidia gpu_toolkit=no gpu_vram_mb=24564
    run model
    assert_output qwen3:4b-instruct-2507-q4_K_M
}

overview() {
    lib 'recommend_stacks "$1" - "${2:-}"; rec_overview "${3:-}"' "$BATS_TEST_TMPDIR/profile" "$@"
}

@test "the overview groups every stack, in order, with reasons" {
    profile 4 7900
    run overview
    assert_success
    run grep -E '^  [A-Z]' <<< "$output"
    assert_output $'  Fits on this server\n  Over capacity\n  Not supported here'
    run overview
    assert_output_contains 'coming soon; needs'
    assert_output_contains 'needs about'
}

@test "unsupported stacks are shown but can't be picked" {
    profile 16 31900 os_supported=no
    run overview
    assert_output_contains 'Not supported here'
    run lib 'recommend_stacks "$1"; rec_selectable' "$BATS_TEST_TMPDIR/profile"
    assert_success
    assert_output ""
}

@test "selectable stacks come in group order, without planned ones" {
    profile 4 7900
    run lib 'recommend_stacks "$1"; rec_selectable | tr "\n" " "' "$BATS_TEST_TMPDIR/profile"
    assert_output "postgres object-storage dashboard monitoring monitoring-agent llm jupyter langfuse pipelines "
}

@test "stacks on another server are left out of this server's list" {
    profile 16 31900
    run overview postgres local
    refute_output_contains 'Assigned to another server'
    run lib 'recommend_stacks "$1" - postgres; rec_selectable local' "$BATS_TEST_TMPDIR/profile"
    refute_output_contains 'postgres'
}

@test "a stack whose dependency can't run here is unsupported too" {
    profile 16 31900
    run lib 'STACK_ARCH[llm]=arm64; recommend_stacks "$1"; echo "${REC_VERDICT[jupyter]}: ${REC_REASON[jupyter]}"' "$BATS_TEST_TMPDIR/profile"
    assert_output "unsupported: needs LLM gateway (Ollama + LiteLLM): no amd64 image"
}

# The install menu's functions, with the menu around them faked.
menu() {
    local defs
    defs=$(fns ai-engineering-lab.sh load_recommendations confirm_over_capacity)
    lib "$defs"$'\n''SCRIPT_DIR="$REPO_ROOT/scripts"; STATES_KNOWN=false
        ui_confirm() { echo "ASK: $1"; return '"$1"'; }
        '"$2" "$BATS_TEST_TMPDIR/profile"
}

@test "without a scan the menu offers one, and carries on when declined" {
    run menu 1 'load_recommendations || echo catalog-order'
    assert_success
    assert_output_contains "hasn't been scanned"
    assert_output_contains 'ASK: Scan it now'
    assert_output_contains 'catalog-order'
}

@test "installing something over capacity asks first, with the reason" {
    profile 4 7900
    run menu 1 'recommend_stacks "$1"; confirm_over_capacity postgres && echo quiet
        confirm_over_capacity jupyter || echo cancelled'
    assert_output_contains 'quiet'
    assert_output_contains "Over this server's capacity"
    assert_output_contains 'JupyterLab: needs about'
    assert_output_contains 'ASK: Install anyway?'
    assert_output_contains 'cancelled'
}

@test "the capacity panel shows the room left for RAM and disk, and what the lab takes" {
    profile 8 32000 disk_free_storage_gb=200
    local defs
    defs=$(fns ai-engineering-lab.sh _capacity_bar _capacity_row show_server_capacity)
    run lib "$defs"$'\n''NC="" BLUE="" GREEN="" RED="" DIM="" BOLD=""
        AI_ENGINEERING_LAB_PROFILE="$1"; recommend_stacks "$1" postgres,object-storage; show_server_capacity' "$BATS_TEST_TMPDIR/profile"
    assert_success
    assert_output_contains "room for new stacks"
    assert_output_contains "RAM"
    grep -Eq "Installed stacks +3.4 GB" <<< "$output"
    grep -Eq "Free for new stacks +21.4 GB" <<< "$output"
    grep -Eq "Held back +6.3 GB" <<< "$output"
    assert_output_contains "Disk"
    grep -Eq "Installed stacks +5 GB" <<< "$output"
    grep -Eq "Free for new stacks +190 GB" <<< "$output"
    grep -Eq "Kept free +10 GB" <<< "$output"
}

@test "the stacks that can't run here are listed one per line with why" {
    profile 8 32000
    local defs
    defs=$(fns ai-engineering-lab.sh show_unsupported)
    run lib "$defs"$'\n''NC="" RED="" DIM="" BOLD=""
        is_local_stack() { true; }
        STACK_ARCH[postgres]=arm64
        AI_ENGINEERING_LAB_PROFILE="$1"; recommend_stacks "$1" -; show_unsupported' "$BATS_TEST_TMPDIR/profile"
    assert_success
    assert_output_contains "Can't run on this server"
    assert_output_contains "PostgreSQL + pgAdmin"
    assert_output_contains "no amd64 image"
}

@test "picker lines leave room for gum's cursor in 80 columns" {
    run lib 'for s in "${STACK_ORDER[@]}"; do
        for g in "${REC_GROUP_SHORT[@]}"; do
            line="$(rec_label "$s")  $g"
            [ "${#line}" -le 74 ] || echo "$line"
        done
    done'
    assert_success
    assert_output ""
}

@test "32 GB with a 24 GB NVIDIA GPU: nothing is unsupported, and vLLM fits" {
    profile 16 31900 gpu=nvidia gpu_vram_mb=24000 gpu_toolkit=yes
    run verdicts
    assert_output_contains 'vllm'
    [[ "$output" != *'unsupported:'* ]]
    run reason vllm
    assert_output 'fits in the RAM left'
}

@test "a GPU under vLLM's minimum VRAM: not supported; an unknown size passes" {
    profile 16 31900 gpu=nvidia gpu_vram_mb=6144 gpu_toolkit=yes
    run reason vllm
    assert_output "needs an NVIDIA GPU with 8 GB of memory; this server's GPU has 6 GB"
    profile 16 31900 gpu=nvidia gpu_vram_mb=8188 gpu_toolkit=yes
    run reason vllm
    assert_output 'fits in the RAM left'
    profile 16 31900 gpu=nvidia gpu_toolkit=yes
    run reason vllm
    assert_output 'fits in the RAM left'
}

