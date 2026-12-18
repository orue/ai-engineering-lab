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
fits: dashboard
not-recommended: postgres object-storage llm jupyter langfuse pipelines monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant forgejo mlflow zenml
unsupported: vllm'
}

@test "2 vCPU / 4 GB: the data stacks, no model" {
    profile 2 3900
    run verdicts
    assert_output 'lite=true small=false
recommended: postgres object-storage dashboard
fits: n8n
not-recommended: llm jupyter langfuse pipelines monitoring monitoring-agent metabase mongodb lakehouse streaming open-webui qdrant forgejo mlflow zenml
unsupported: vllm'
}

@test "4 vCPU / 8 GB: Tier 1 lite, without JupyterLab" {
    profile 4 7900
    run verdicts
    assert_output 'lite=true small=false
recommended: postgres object-storage llm dashboard
fits: metabase mongodb n8n open-webui qdrant mlflow zenml
not-recommended: jupyter langfuse pipelines monitoring monitoring-agent lakehouse streaming forgejo
unsupported: vllm'
    run reason jupyter
    assert_output 'left out of Tier 1 lite'
}

@test "8 vCPU / 16 GB arm64: all of Tier 1" {
    profile 8 15900 arch=aarch64
    run verdicts
    assert_output 'lite=false small=false
recommended: postgres object-storage llm jupyter dashboard
not-recommended: langfuse pipelines monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant forgejo mlflow zenml
unsupported: vllm'
}

@test "16 vCPU / 32 GB: Tier 1 next, then no planned stack is recommended" {
    profile 16 31900
    run verdicts
    assert_output 'lite=false small=false
recommended: postgres object-storage llm jupyter dashboard
fits: langfuse pipelines monitoring monitoring-agent metabase mongodb n8n streaming open-webui qdrant forgejo mlflow zenml
not-recommended: lakehouse
unsupported: vllm'
    run verdicts postgres,object-storage,llm,jupyter,dashboard
    assert_output 'lite=false small=false
installed: postgres object-storage llm jupyter dashboard
recommended: langfuse pipelines monitoring monitoring-agent
fits: mongodb n8n open-webui mlflow zenml
not-recommended: metabase lakehouse streaming qdrant forgejo
unsupported: vllm'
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
    assert_output 'lite=false small=true
unsupported: postgres object-storage llm jupyter langfuse pipelines dashboard monitoring monitoring-agent metabase mongodb n8n lakehouse streaming open-webui qdrant vllm forgejo mlflow zenml'
    profile 16 31900 arch=riscv64
    run reason postgres
    assert_output "this CPU architecture isn't supported"
}

@test "stacks on another server satisfy dependencies and use no RAM" {
    profile 4 12000
    run verdicts - postgres,object-storage
    assert_output_contains 'elsewhere: postgres object-storage'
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
    assert_output $'  Recommended for this server\n  Also fits\n  Not recommended\n  Not supported here'
    run overview
    assert_output_contains 'left out of Tier 1 lite'
    assert_output_contains 'coming soon; needs'
    assert_output_contains '2500 MB'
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
    assert_output "postgres object-storage llm dashboard jupyter langfuse pipelines monitoring monitoring-agent "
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
    defs=$(fns ai-engineering-lab.sh load_recommendations confirm_not_recommended)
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

@test "installing something not recommended asks first, with the reason" {
    profile 4 7900
    run menu 1 'recommend_stacks "$1"; confirm_not_recommended postgres && echo quiet
        confirm_not_recommended jupyter || echo cancelled'
    assert_output_contains 'quiet'
    assert_output_contains 'JupyterLab: left out of Tier 1 lite'
    assert_output_contains 'ASK: Install anyway?'
    assert_output_contains 'cancelled'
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

@test "32 GB with a 24 GB NVIDIA GPU: Tier 1, the GPU model, and vLLM fits" {
    profile 16 31900 gpu=nvidia gpu_vram_mb=24000 gpu_toolkit=yes
    run verdicts
    assert_output_contains 'lite=false small=false'
    assert_output_contains 'recommended: postgres object-storage llm jupyter dashboard'
    [[ "$output" != *'unsupported:'* ]]
    run reason vllm
    assert_output 'fits in the RAM left'
}

@test "a GPU under vLLM's minimum VRAM: not supported; an unknown size passes" {
    profile 16 31900 gpu=nvidia gpu_vram_mb=6144 gpu_toolkit=yes
    run reason vllm
    assert_output 'needs 8 GB of GPU memory'
    profile 16 31900 gpu=nvidia gpu_vram_mb=8188 gpu_toolkit=yes
    run reason vllm
    assert_output 'fits in the RAM left'
    profile 16 31900 gpu=nvidia gpu_toolkit=yes
    run reason vllm
    assert_output 'fits in the RAM left'
}

# The figures in docs/REQUIREMENTS.md come from the catalog and the engine.
@test "the documented minimum RAM per Tier 1 form matches the engine" {
    run lib 'gb() { awk -v m="$1" "BEGIN { printf \"%.0f\", m / 1024 + 0.499 }"; }
        mapfile -t t1 < <(stacks_in_tier minimum)
        echo "| Full Tier 1 | $(gb "$(rec_ram_needed_mb "$(stacks_ram_total "${t1[@]}")")") GB |"
        echo "| Tier 1 lite | $(gb "$(rec_ram_needed_mb "$(REC_LITE=true; rec_ram_total postgres object-storage llm dashboard)")") GB |"
        echo "| Data stacks and dashboard | $(gb "$(rec_ram_needed_mb "$(REC_LITE=true; rec_ram_total postgres object-storage dashboard)")") GB |"'
    assert_success
    local line
    while IFS= read -r line; do
        grep -qF "$line" "$BATS_TEST_DIRNAME/../../docs/REQUIREMENTS.md" || { echo "REQUIREMENTS.md lacks: $line"; return 1; }
    done <<< "$output"
}

@test "stacks placed on no server are 'unplaced', neither elsewhere nor recommended" {
    profile 4 12000
    run lib 'recommend_stacks "$1" - "" "" langfuse,vllm
        echo "${REC_VERDICT[langfuse]} ${REC_VERDICT[vllm]} ${REC_REASON[langfuse]}"' "$BATS_TEST_TMPDIR/profile"
    assert_output "unplaced unplaced not placed on any server"
}

@test "an unplaced stack that is installed here stays installed" {
    profile 4 12000 stacks_installed=postgres
    run lib 'recommend_stacks "$1" - "" "" postgres,langfuse; echo "${REC_VERDICT[postgres]} ${REC_VERDICT[langfuse]}"' "$BATS_TEST_TMPDIR/profile"
    assert_output "installed unplaced"
}

@test "unplaced stacks are not selectable and say why" {
    profile 4 12000
    run lib 'recommend_stacks "$1" - "" "" langfuse; rec_selectable | grep -c "^langfuse$" || true
        LOAD_FREE_MAX_MB=800 LOAD_FREE_MAX_SERVER=ziggy; rec_overview | grep -A1 "Not placed"' "$BATS_TEST_TMPDIR/profile"
    assert_output_contains "0"
    assert_output_contains "no server has that free (most: 800 MB on ziggy)"
}

@test "the overview says when nothing more fits" {
    profile 4 4000
    run lib 'recommend_stacks "$1" - postgres,object-storage,llm,jupyter,dashboard,langfuse,pipelines,monitoring,monitoring-agent ""
        for s in $(catalog_stacks); do [ "${REC_VERDICT[$s]}" = elsewhere ] || REC_VERDICT[$s]=not-recommended; done
        rec_overview' "$BATS_TEST_TMPDIR/profile"
    assert_output_contains "Nothing more fits on this server"
}
