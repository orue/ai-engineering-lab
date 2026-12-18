#!/usr/bin/env bash
# scan-server.sh — Scan this machine and save its server profile.
#
# Usage: ./scripts/scan-server.sh [--json|--profile]
#   (no option)  Print a readable summary
#   --json       Print the profile as JSON
#   --profile    Print the profile as key=value lines
#
# Changes nothing except the profile file
# (~/.config/ai-engineering-lab/server-profile). Needs no root.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib-ai-engineering-lab.sh"

mode=summary
case "${1:-}" in
    "") ;;
    --json) mode=json ;;
    --profile) mode=profile ;;
    -h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

load_config 2>/dev/null || true
scan_server
saved=true
server_profile_save || saved=false

row() { printf '  %-12s %s\n' "$1" "$2"; }
gb() { [[ "$1" =~ ^[0-9]+$ ]] && awk -v m="$1" 'BEGIN { printf "%.1f GB", m / 1024 }' || echo unknown; }

# What Tier 1 means on this machine.
advice() {
    local full lite
    local -a tier1
    [ "$saved" = true ] && recommend_stacks "$AI_ENGINEERING_LAB_PROFILE" - "$(stacks_elsewhere)" "$(external_stacks)" "$(stacks_unplaced)" || return 0
    mapfile -t tier1 < <(stacks_in_tier minimum)
    full=$(rec_ram_needed_mb "$(stacks_ram_total "${tier1[@]}")")
    # With the lite estimates the engine uses, without the stacks lite leaves out.
    lite=$(rec_ram_needed_mb "$((STACK_LITE_RAM_MB[postgres] + STACK_LITE_RAM_MB[object-storage] + STACK_LITE_RAM_MB[llm] + STACK_LITE_RAM_MB[dashboard]))")
    if [ "$REC_TOO_SMALL" = true ]; then
        ui_warning "Too small for Tier 1: ${REC_REASON[postgres]}. Tier 1 lite needs about $(gb "$lite"), the full Tier 1 $(gb "$full")."
    elif [ "$REC_LITE" = true ]; then
        echo "  Room for Tier 1 lite (smaller model, no JupyterLab). The full Tier 1 needs about $(gb "$full")."
    else
        echo "  Room for the full Tier 1."
    fi
    echo
}

summary() {
    local gpu os
    ui_header "Server scan"
    row CPU "${SCAN[cpus]} x ${SCAN[cpu_model]} (${SCAN[arch]})"
    row Memory "$(gb "${SCAN[ram_total_mb]}") total, $(gb "${SCAN[ram_available_mb]}") available, $(gb "${SCAN[swap_mb]}") swap"
    row Disk "${SCAN[disk_free_storage_gb]} GB free for containers, ${SCAN[disk_free_home_gb]} GB free in home"
    case "${SCAN[gpu]}" in
        nvidia)
            gpu="${SCAN[gpu_count]} x ${SCAN[gpu_model]}, $(gb "${SCAN[gpu_vram_mb]}") VRAM, driver ${SCAN[gpu_driver]}"
            [ "${SCAN[gpu_toolkit]}" = yes ] || gpu+=" (container toolkit not set up)" ;;
        nvidia-no-driver) gpu="NVIDIA card found, but nvidia-smi doesn't work: install the driver" ;;
        other) gpu="not supported for acceleration" ;;
        *) gpu="none" ;;
    esac
    row GPU "$gpu"
    os="${SCAN[os_id]} ${SCAN[os_version]}, kernel ${SCAN[kernel]}, systemd ${SCAN[systemd]}, cgroup v2 ${SCAN[cgroup_v2]}"
    [ "${SCAN[os_supported]}" = yes ] || os+=" (unsupported: needs Ubuntu 24.04 or newer)"
    row OS "$os"
    row Machine "${SCAN[provider]} (virtualization: ${SCAN[virt]})"
    row "Public IP" "$(printf '%s' "${SCAN[public_ipv4]} ${SCAN[public_ipv6]}" | awk '{ $1 = $1; print }' | grep . || echo "none on this machine's interfaces")"
    row "Private IP" "${SCAN[private_ips]:-none}"
    row Tailscale "$([ "${SCAN[tailscale]}" = yes ] && echo "${SCAN[tailscale_ip]:-installed, no address}" || echo "not installed")"
    row UFW "${SCAN[ufw]}"
    row Listening "${SCAN[ports_listening]:-unknown}"
    row Runtime "${SCAN[runtime]} ${SCAN[runtime_version]}"
    row Stacks "${SCAN[stacks_installed]:-none installed}"
    echo
    advice
    case "${SCAN[provider]}" in
        bare-metal) ;;
        *) echo -e "  ${DIM}A cloud server can be reachable from the internet without a public IP here (NAT).${NC}" ;;
    esac
}

case "$mode" in
    summary) summary ;;
    json) server_profile_json ;;
    profile) server_profile_print ;;
esac

if [ "$saved" = false ]; then
    ui_warning "Couldn't save the profile to $AI_ENGINEERING_LAB_PROFILE" >&2
    exit 1
fi
[ "$mode" != summary ] || echo -e "  ${DIM}Saved to $AI_ENGINEERING_LAB_PROFILE${NC}"
