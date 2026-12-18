#!/usr/bin/env bash
# lib-recommend.sh — What to install on a server, from its profile and the
# catalog. Sourced by lib-ai-engineering-lab.sh. recommend_stacks reads only the
# profile file and the catalog arrays, so the same input gives the same answer.
# The rules are described in docs/SERVER-SCAN.md.
# Its data and results are read by the scripts that source it, not here.
# shellcheck disable=SC2034

# ── Budget ────────────────────────────────────────────────────
# RAM kept for the OS: a share of the total, within these bounds.
REC_OS_RESERVE_PCT=10
REC_OS_RESERVE_MIN_MB=768     # an idle Ubuntu server and the runtime
REC_OS_RESERVE_MAX_MB=2048    # a large machine's OS needs no more
# The share of the remaining RAM stacks may fill; the rest absorbs peaks.
REC_BUDGET_PCT=85
# Disk kept free for logs, image updates and the OS.
REC_DISK_RESERVE_GB=10
# VRAM from which the larger model is the default (8 GB cards report ~8188).
REC_GPU_MODEL_VRAM_MB=8000

# ── Requirements per stack (estimates, not measurements) ──────
# STACK_RAM_MB (typical use) is with the rest of the catalog.
declare -A STACK_MIN_RAM_MB=(
    [postgres]=512
    [object-storage]=128
    [llm]=3072
    [jupyter]=1024
    [dashboard]=32
    [langfuse]=3072
    [pipelines]=2048
    [monitoring]=768
    [monitoring-agent]=256
)

declare -A STACK_MIN_CPU=(
    [postgres]=1
    [object-storage]=1
    [llm]=2
    [jupyter]=1
    [dashboard]=1
    [langfuse]=2
    [pipelines]=2
    [monitoring]=2
    [monitoring-agent]=1
)

# Images and a little data.
declare -A STACK_DISK_GB=(
    [postgres]=3
    [object-storage]=2
    [llm]=10
    [jupyter]=8
    [dashboard]=1
    [langfuse]=10
    [pipelines]=8
    [monitoring]=5
    [monitoring-agent]=2
)

# both | amd64 | arm64: an architecture counts only if every image has it.
# Planned stacks are verified when their images are chosen.
declare -A STACK_ARCH=(
    [postgres]=both
    [object-storage]=both
    [llm]=both
    [jupyter]=both
    [dashboard]=both
    [langfuse]=both
    [pipelines]=both
    [monitoring]=both
    [monitoring-agent]=both
)

# none | optional | required
declare -A STACK_GPU=(
    [postgres]=none
    [object-storage]=none
    [llm]=optional
    [jupyter]=optional
    [dashboard]=none
    [langfuse]=none
    [pipelines]=none
    [monitoring]=none
    [monitoring-agent]=none
)

# Only where STACK_GPU is required. Checked against the scan's gpu_vram_mb at
# 1000 MB per GB, since 8 GB cards report about 8188 MB.
declare -A STACK_MIN_VRAM_GB=()

# ── Tier 1 lite ───────────────────────────────────────────────
# Used when the full Tier 1 is over the machine's budget: a 1B model, and these
# stacks are left out.
declare -A STACK_LITE_RAM_MB=([postgres]=1500 [object-storage]=300 [llm]=2500 [dashboard]=50)
declare -A STACK_LITE_MIN_RAM_MB=([llm]=2048)
LITE_EXCLUDED=(jupyter)

# ── Results of recommend_stacks ───────────────────────────────
declare -A REC_VERDICT=()  # installed | elsewhere | unplaced | external | recommended | fits | not-recommended | unsupported
declare -A REC_REASON=()
REC_BUDGET_MB=0
REC_LITE=false
REC_TOO_SMALL=false

_rec_in() { # _rec_in <word> <word>...
    local w="$1" x
    shift
    for x in "$@"; do [ "$x" = "$w" ] && return 0; done
    return 1
}

_rec_num() { # the value if it is a number, else the fallback
    [[ "$1" =~ ^[0-9]+$ ]] && echo "$1" || echo "$2"
}

_rec_ram() { # RAM_MB of a stack, in the current (lite or full) form
    if [ "$REC_LITE" = true ] && [ -n "${STACK_LITE_RAM_MB[$1]:-}" ]; then echo "${STACK_LITE_RAM_MB[$1]}"
    else echo "${STACK_RAM_MB[$1]:-0}"; fi
}

_rec_min_ram() {
    if [ "$REC_LITE" = true ] && [ -n "${STACK_LITE_MIN_RAM_MB[$1]:-}" ]; then echo "${STACK_LITE_MIN_RAM_MB[$1]}"
    else echo "${STACK_MIN_RAM_MB[$1]:-0}"; fi
}

# Why a stack can't run here at all, or nothing. Uses the caller's os_ok, arch,
# gpu, vram. An unknown VRAM size passes.
_rec_unsupported() {
    local s="$1" min_vram="${STACK_MIN_VRAM_GB[$1]:-0}"
    if [ "$os_ok" = no ]; then echo "this OS isn't supported (Ubuntu 24.04 or newer)"
    elif [ "$arch" != amd64 ] && [ "$arch" != arm64 ]; then echo "this CPU architecture isn't supported"
    elif [ "${STACK_ARCH[$s]:-both}" != both ] && [ "${STACK_ARCH[$s]}" != "$arch" ]; then
        echo "no $arch image"
    elif [ "${STACK_GPU[$s]:-none}" = required ] && [ "$gpu" != nvidia ]; then echo "needs an NVIDIA GPU"
    elif [ "$min_vram" -gt 0 ] && [ "$vram" -gt 0 ] && [ "$vram" -lt $((min_vram * 1000)) ]; then
        echo "needs $min_vram GB of GPU memory"
    fi
}

# Whether a stack and everything it still needs fit in what is left. Sets
# `bundle`, `need_mb`, `need_gb` and, when it doesn't fit, `why`. Uses the
# caller's state.
_rec_check() {
    local s="$1" d min_mb=0
    bundle=() need_mb=0 need_gb=0 why=""
    while read -r d; do
        [ -n "${taken[$d]:-}" ] && continue
        bundle+=("$d")
    done < <(stack_deps_resolved "$s")

    for d in "${bundle[@]}"; do
        local dep_of=""
        [ "$d" = "$s" ] || dep_of="needs $(catalog_name "$d"): "
        why=$(_rec_unsupported "$d")
        if [ -z "$why" ] && [ "$REC_LITE" = true ] && _rec_in "$d" "${LITE_EXCLUDED[@]}"; then
            why="left out of Tier 1 lite"
        fi
        if [ -z "$why" ] && [ "$cpus" -lt "${STACK_MIN_CPU[$d]:-1}" ]; then
            why="needs ${STACK_MIN_CPU[$d]} CPUs, this server has $cpus"
        fi
        if [ -n "$why" ]; then why="$dep_of$why"; return 1; fi
        need_mb=$((need_mb + $(_rec_ram "$d")))
        min_mb=$((min_mb + $(_rec_min_ram "$d")))
        need_gb=$((need_gb + ${STACK_DISK_GB[$d]:-0}))
    done

    local left=$((REC_BUDGET_MB - used_mb))
    [ "$left" -ge 0 ] || left=0
    if [ "$need_mb" -gt "$left" ]; then
        why="needs about $need_mb MB of RAM with what it requires, $left MB left"
        if [ "$swap" = 0 ] && [ "$min_mb" -le "$left" ]; then why+=" (adding swap would let it run)"; fi
        return 1
    fi
    if [ "$need_gb" -gt "$disk_left" ]; then
        why="needs about $need_gb GB of disk, $disk_left GB free above the reserve"
        return 1
    fi
    return 0
}

# recommend_stacks [profile file] [installed, comma-separated | -] [elsewhere] [external] [unplaced]
# "-" (the default) takes the installed stacks from the profile. Stacks
# "elsewhere" run on another server: they satisfy dependencies and use no RAM
# here. So do "external" ones, provided from outside the lab. "unplaced" ones
# (multi-server: on no server) are neither: they get no recommendation, and
# the verdict "unplaced" unless installed here. Fills REC_VERDICT and REC_REASON for every catalog stack, REC_BUDGET_MB,
# REC_LITE and REC_TOO_SMALL. Fails when the profile can't tell the RAM.
recommend_stacks() {
    local file="${1:-$AI_ENGINEERING_LAB_PROFILE}" installed="${2:--}" elsewhere="${3:-}" external="${4:-}" unplaced="${5:-}"
    REC_VERDICT=() REC_REASON=() REC_BUDGET_MB=0 REC_LITE=false REC_TOO_SMALL=false

    _rec_get() { server_profile_get "$1" "$file" || true; }

    local total available lab reserve other=0 usable cpus swap disk_left os_ok arch gpu vram
    total=$(_rec_get ram_total_mb)
    [[ "$total" =~ ^[0-9]+$ ]] || return 1
    available=$(_rec_num "$(_rec_get ram_available_mb)" "$total")
    lab=$(_rec_get ram_lab_mb)
    reserve=$((total * REC_OS_RESERVE_PCT / 100))
    [ "$reserve" -ge "$REC_OS_RESERVE_MIN_MB" ] || reserve=$REC_OS_RESERVE_MIN_MB
    [ "$reserve" -le "$REC_OS_RESERVE_MAX_MB" ] || reserve=$REC_OS_RESERVE_MAX_MB
    # Memory taken by things that aren't the lab. Unknown lab use would count
    # the lab's own containers against it, so nothing is subtracted then.
    if [[ "$lab" =~ ^[0-9]+$ ]]; then other=$((total - available - lab - reserve)); fi
    [ "$other" -ge 0 ] || other=0
    usable=$((total - reserve - other))
    [ "$usable" -ge 0 ] || usable=0
    REC_BUDGET_MB=$((usable * REC_BUDGET_PCT / 100))

    cpus=$(_rec_num "$(_rec_get cpus)" 1)
    swap=$(_rec_num "$(_rec_get swap_mb)" unknown)
    disk_left=$(_rec_num "$(_rec_get disk_free_storage_gb)" 1000000)
    disk_left=$((disk_left - REC_DISK_RESERVE_GB))
    [ "$disk_left" -ge 0 ] || disk_left=0
    os_ok=$(_rec_get os_supported)
    case "$(_rec_get arch)" in
        x86_64 | amd64) arch=amd64 ;;
        aarch64 | arm64) arch=arm64 ;;
        *) arch=other ;;
    esac
    gpu=$(_rec_get gpu)
    vram=$(_rec_num "$(_rec_get gpu_vram_mb)" 0)
    [ "$installed" != - ] || installed=$(_rec_get stacks_installed)

    local s
    local -a tier1=()
    for s in $(stacks_in_tier minimum); do
        [[ ",$elsewhere,$external," == *",$s,"* ]] || tier1+=("$s")
    done
    [ "$(stacks_ram_total "${tier1[@]}")" -le "$REC_BUDGET_MB" ] || REC_LITE=true

    local used_mb=0 need_mb need_gb why next_tier="" tier d
    local -a bundle order
    local -A taken=()
    mapfile -t order < <(catalog_stacks)
    mapfile -t order < <(stack_deps_resolved "${order[@]}")

    for s in "${order[@]}"; do
        if [[ ",$external," == *",$s,"* && ",$installed," != *",$s,"* ]]; then
            taken[$s]=1
            REC_VERDICT[$s]=external REC_REASON[$s]="provided by your S3 provider"
            continue
        fi
        if [[ ",$elsewhere," == *",$s,"* ]]; then
            taken[$s]=1
            REC_VERDICT[$s]=elsewhere REC_REASON[$s]="runs on another server"
            continue
        fi
        [[ ",$installed," == *",$s,"* ]] || continue
        taken[$s]=1
        used_mb=$((used_mb + $(_rec_ram "$s")))
        REC_VERDICT[$s]=installed REC_REASON[$s]="installed"
    done

    # The next step: the lowest tier that still misses a stack this server can have.
    for tier in minimum recommended; do
        for s in $(stacks_in_tier "$tier"); do
            [ -z "${taken[$s]:-}" ] && [ -z "$(_rec_unsupported "$s")" ] || continue
            [ "$REC_LITE" = true ] && _rec_in "$s" "${LITE_EXCLUDED[@]}" && continue
            next_tier=$tier
            break 2
        done
    done
    # A server with no room for the database has no next step.
    if [ -z "${taken[postgres]:-}" ] && ! _rec_check postgres; then next_tier=""; fi

    for s in "${order[@]}"; do
        [ -n "$next_tier" ] && [ -z "${taken[$s]:-}" ] || continue
        [[ ",$unplaced," != *",$s,"* ]] || continue
        _rec_in "$s" "${STACK_ORDER[@]}" && [ "$(stack_tier "$s")" = "$next_tier" ] || continue
        _rec_check "$s" || continue
        for d in "${bundle[@]}"; do
            taken[$d]=1
            REC_VERDICT[$d]=recommended
            REC_REASON[$d]="next step: Tier $([ "$next_tier" = minimum ] && echo 1 || echo 2)"
            [ "$REC_LITE" = true ] && REC_REASON[$d]+=" (lite)"
        done
        used_mb=$((used_mb + need_mb))
        disk_left=$((disk_left - need_gb))
    done

    for s in "${order[@]}"; do
        [ -z "${REC_VERDICT[$s]:-}" ] || continue
        why=$(_rec_unsupported "$s")
        # What it depends on has to run here too, unless it runs elsewhere.
        for d in $(stack_deps_resolved "$s"); do
            if [ -z "$why" ] && [ "$d" != "$s" ] && [ "${REC_VERDICT[$d]:-}" != elsewhere ] \
                && [ "${REC_VERDICT[$d]:-}" != external ] \
                && [ -n "$(_rec_unsupported "$d")" ]; then
                why="needs $(catalog_name "$d"): $(_rec_unsupported "$d")"
            fi
        done
        if [ -n "$why" ]; then
            REC_VERDICT[$s]=unsupported REC_REASON[$s]=$why
        elif _rec_check "$s"; then
            REC_VERDICT[$s]=fits REC_REASON[$s]="fits in the RAM left"
        else
            REC_VERDICT[$s]=not-recommended REC_REASON[$s]=$why
        fi
    done

    case "${REC_VERDICT[postgres]}" in not-recommended | unsupported) REC_TOO_SMALL=true ;; esac
    for s in ${unplaced//,/ }; do
        [ "${REC_VERDICT[$s]:-}" != installed ] || continue
        REC_VERDICT[$s]=unplaced REC_REASON[$s]="not placed on any server"
    done
    unset -f _rec_get
    return 0
}

# The smallest total RAM, in MB, whose budget holds the given stacks' RAM sum.
rec_ram_needed_mb() {
    local sum="$1" usable total reserve
    usable=$(((sum * 100 + REC_BUDGET_PCT - 1) / REC_BUDGET_PCT))
    total=$((usable + REC_OS_RESERVE_MIN_MB))
    reserve=$((total * REC_OS_RESERVE_PCT / 100))
    if [ "$reserve" -gt "$REC_OS_RESERVE_MIN_MB" ]; then
        total=$(((usable * 100 + 99 - REC_OS_RESERVE_PCT) / (100 - REC_OS_RESERVE_PCT)))
        [ $((total - usable)) -le "$REC_OS_RESERVE_MAX_MB" ] || total=$((usable + REC_OS_RESERVE_MAX_MB))
    fi
    echo "$total"
}

# Scan and save when there is no current profile. In a subshell, so the
# caller's service states stay as they are.
ensure_server_profile() {
    [ "$(server_profile_status)" = ok ] && return 0
    (scan_server && server_profile_save)
}

# The stacks the server registry places on other servers, comma-separated.
stacks_elsewhere() {
    local s out=""
    for s in "${STACK_ORDER[@]}"; do
        is_local_stack "$s" || [ -z "$(server_of_stack "$s")" ] || out+="${out:+,}$s"
    done
    echo "$out"
}

# The stacks the registry places on no server (multi-server only), comma-separated:
# nothing could take them, or they are newer than the server list. An external
# provider isn't a server either, but it isn't missing.
stacks_unplaced() {
    local s out=""
    load_config 2>/dev/null || return 0
    [ "${DEPLOYMENT_MODE:-single}" = multi ] || return 0
    for s in "${STACK_ORDER[@]}"; do
        stack_per_server "$s" && continue
        [ -z "$(server_of_stack "$s")" ] || continue
        stack_external "$s" && continue
        out+="${out:+,}$s"
    done
    echo "$out"
}

# Tier 1 as it suits this server: without the stacks lite leaves out. Doesn't
# scan; without a current profile it is the full Tier 1.
tier1_for_server() {
    local s
    REC_LITE=false
    if [ "$(server_profile_status)" = ok ]; then
        recommend_stacks "$AI_ENGINEERING_LAB_PROFILE" - "$(stacks_elsewhere)" "$(external_stacks)" || REC_LITE=false
    fi
    for s in $(stacks_in_tier minimum); do
        [ "$REC_LITE" = true ] && _rec_in "$s" "${LITE_EXCLUDED[@]}" && continue
        stack_external "$s" && continue
        echo "$s"
    done
    return 0
}

# ── For the install menus ─────────────────────────────────────

# The order the install menus show the verdicts in.
REC_GROUPS=(recommended fits not-recommended unsupported installed elsewhere unplaced external)
declare -A REC_GROUP_TITLES=(
    [recommended]="Recommended for this server"
    [fits]="Also fits"
    [not-recommended]="Not recommended"
    [unsupported]="Not supported here"
    [installed]="Installed"
    [elsewhere]="Assigned to another server"
    [unplaced]="Not placed on any server"
    [external]="Provided externally"
)

# Short forms for the picker lines, which have to fit in 80 columns.
declare -A REC_GROUP_SHORT=(
    [recommended]="Recommended" [fits]="Also fits" [not-recommended]="Not recommended"
    [installed]="Installed" [elsewhere]="Elsewhere" [unplaced]="Not placed" [external]="External"
)

# The short verdict for a picker line: stacks assigned to another server name it.
rec_group_short() {
    local server=""
    if [ "${REC_VERDICT[$1]}" = elsewhere ]; then
        server=$(server_of_stack "$1" 2>/dev/null || true)
        [ -z "$server" ] || { echo "On $server"; return; }
    fi
    echo "${REC_GROUP_SHORT[${REC_VERDICT[$1]}]}"
}

_rec_tier_label() {
    case "$(stack_tier "$1")" in
        minimum) echo "Tier 1" ;; recommended) echo "Tier 2" ;; *) echo "Optional" ;;
    esac
}

# One menu line for a stack: name, tier and RAM.
rec_label() {
    printf '%-34s %-8s %5s MB' "$(catalog_name "$1")" "$(_rec_tier_label "$1")" "$(_rec_ram "$1")"
}

# RAM, in MB, of the given stacks in the form this server would run them.
rec_ram_total() {
    local s total=0
    for s in "$@"; do total=$((total + $(_rec_ram "$s"))); done
    echo "$total"
}

# Every stack under its group, with the reason. Planned ones say "coming soon".
# After recommend_stacks. "local" leaves out stacks assigned elsewhere.
rec_overview() {
    local only="${1:-}" group s note shown
    for group in "${REC_GROUPS[@]}"; do
        [ "$only" = local ] && [ "$group" = elsewhere ] && continue
        if [ "$group" = elsewhere ]; then _rec_overview_elsewhere; continue; fi
        shown=false
        for s in $(catalog_stacks); do
            [ "${REC_VERDICT[$s]}" = "$group" ] || continue
            if [ "$shown" = false ]; then
                echo -e "  ${BOLD}${REC_GROUP_TITLES[$group]}${NC}"
                shown=true
            fi
            note=""
            case "$group" in
                installed | elsewhere | external) ;;
                unplaced) note="$(_rec_unplaced_note "$s")" ;;
                *) note=${REC_REASON[$s]} ;;
            esac
            _rec_in "$s" "${PLANNED_STACKS[@]}" && note="coming soon; $note"
            echo -e "    $(rec_label "$s")  ${DIM}${note}${NC}"
        done
    done
    local any=false
    for s in $(catalog_stacks); do
        case "${REC_VERDICT[$s]:-}" in recommended | fits) any=true ;; esac
    done
    if [ "$any" = false ]; then
        echo
        echo -e "  ${YELLOW}Nothing more fits on this server${NC} (${REC_BUDGET_MB} MB RAM budget, all of it taken or promised)."
    fi
}

# Why a stack on no server can't just be picked: what it needs against the most
# any server has free (placement_load_overview sets that), and what to do.
_rec_unplaced_note() {
    local ram
    ram=$(_rec_ram "$1")
    if [ -n "${LOAD_FREE_MAX_MB:-}" ] && [ "$ram" -gt "$LOAD_FREE_MAX_MB" ]; then
        if [ -n "${LOAD_UNSCANNED:-}" ]; then
            echo "needs about $ram MB; ${LOAD_FREE_MAX_SERVER} has $((LOAD_FREE_MAX_MB > 0 ? LOAD_FREE_MAX_MB : 0)) MB free, ${LOAD_UNSCANNED} isn't scanned"
        else
            echo "needs about $ram MB; no server has that free (most: $((LOAD_FREE_MAX_MB > 0 ? LOAD_FREE_MAX_MB : 0)) MB on ${LOAD_FREE_MAX_SERVER})"
        fi
    else
        echo "place it first: Set up multi-server mode → place stacks"
    fi
}

# The stacks placed on other servers, under the server each one is on.
_rec_overview_elsewhere() {
    local name s shown
    for name in "${SERVER_NAMES[@]}"; do
        [ "$name" != "${THIS_SERVER:-}" ] || continue
        shown=false
        for s in $(catalog_stacks); do
            [ "${REC_VERDICT[$s]:-}" = elsewhere ] && [ "$(server_of_stack "$s")" = "$name" ] || continue
            if [ "$shown" = false ]; then
                echo -e "  ${BOLD}Placed on ${name}: install them there${NC}"
                shown=true
            fi
            echo -e "    $(rec_label "$s")"
        done
    done
}

# The stacks that can be picked, in group order: installable and supported.
# "local" leaves out stacks assigned elsewhere or provided externally. Picking
# an external one only checks the access to it.
rec_selectable() {
    local only="${1:-}" group s
    for group in "${REC_GROUPS[@]}"; do
        [ "$group" = unsupported ] || [ "$group" = unplaced ] && continue
        [ "$only" = local ] && { [ "$group" = elsewhere ] || [ "$group" = external ]; } && continue
        for s in "${STACK_ORDER[@]}"; do
            [ "${REC_VERDICT[$s]}" = "$group" ] && echo "$s"
        done
    done
    return 0
}

# The model install-llm.sh pulls when .env names none.
default_ollama_model() {
    local vram
    ensure_server_profile 2>/dev/null || true
    vram=$(server_profile_get gpu_vram_mb || true)
    if [ "$(server_profile_get gpu_toolkit || true)" = yes ] \
        && [ "$(_rec_num "$vram" 0)" -ge "$REC_GPU_MODEL_VRAM_MB" ]; then
        echo qwen3.5:4b-q4_K_M
    elif recommend_stacks "$AI_ENGINEERING_LAB_PROFILE" - "$(stacks_elsewhere)" "$(external_stacks)" && [ "$REC_LITE" = true ]; then
        echo qwen3:1.7b
    else
        echo qwen3:4b-instruct-2507-q4_K_M
    fi
}
