#!/usr/bin/env bash
# lib-server-profile.sh — Scan the machine and read the saved server profile.
# Sourced by lib-ai-engineering-lab.sh; uses its runtime helpers and arrays.
#
# The profile is "key=value" lines. It is parsed, never sourced. Anything that
# can't be read is "unknown"; the scan needs no root and changes nothing.
# See docs/SERVER-SCAN.md.

AI_ENGINEERING_LAB_PROFILE="${AI_ENGINEERING_LAB_PROFILE:-$HOME/.config/ai-engineering-lab/server-profile}"
SERVER_PROFILE_FORMAT=1
SERVER_PROFILE_MAX_AGE_DAYS=30
# A RAM change above this share of the recorded total makes a profile stale.
SERVER_PROFILE_RAM_DRIFT_PCT=5

# Prefix for /proc, /sys and /etc: empty on a server, a fixture tree in tests.
_SCAN_ROOT="${AI_ENGINEERING_LAB_SCAN_ROOT:-}"

# The profile's keys, in the order they are written.
SERVER_PROFILE_KEYS=(
    format scanned_at scanned_epoch
    arch cpus cpu_model
    ram_total_mb ram_available_mb ram_lab_mb swap_mb
    disk_free_storage_gb disk_free_home_gb
    gpu gpu_device gpu_model gpu_count gpu_vram_mb gpu_driver gpu_toolkit
    os_id os_version os_supported kernel cgroup_v2 systemd
    virt provider
    public_ipv4 public_ipv6 private_ips tailscale tailscale_ip ufw ports_listening
    runtime runtime_version stacks_installed
)

declare -A SCAN=()

_scan_read() { # first line of a file under the scan root, or nothing
    local line=""
    [ -r "$_SCAN_ROOT$1" ] && IFS= read -r line < "$_SCAN_ROOT$1"
    printf '%s' "$line"
}

_scan_meminfo() { # _scan_meminfo <field>: its value in MB, or nothing
    awk -v f="$1:" '$1 == f { print int($2 / 1024) }' "$_SCAN_ROOT/proc/meminfo" 2>/dev/null || true
}

_scan_arch() { uname -m 2>/dev/null || echo unknown; }

_scan_cpus() {
    local n
    n=$(nproc 2>/dev/null || true)
    [ -n "$n" ] || n=$(grep -c '^processor' "$_SCAN_ROOT/proc/cpuinfo" 2>/dev/null || true)
    [ "${n:-0}" != 0 ] && echo "$n" || echo unknown
}

# "yes" when an NVIDIA device is on the PCI bus. Cheap enough for the header.
_scan_gpu_device() {
    local f
    for f in "$_SCAN_ROOT"/sys/class/drm/card*/device/vendor; do
        [ -r "$f" ] || continue
        [ "$(cat "$f")" = 0x10de ] && { echo yes; return; }
    done
    [ -e "$_SCAN_ROOT/dev/nvidia0" ] && { echo yes; return; }
    echo no
}

# AMD or Intel graphics. Virtual display adapters don't count.
_scan_other_gpu() {
    local f
    for f in "$_SCAN_ROOT"/sys/class/drm/card*/device/vendor; do
        [ -r "$f" ] || continue
        case "$(cat "$f")" in 0x1002 | 0x8086) return 0 ;; esac
    done
    return 1
}

_scan_gpu() {
    local out name mem driver n=0 vram=0
    SCAN[gpu_device]=$(_scan_gpu_device)
    SCAN[gpu]=none SCAN[gpu_count]=0 SCAN[gpu_vram_mb]=0 SCAN[gpu_toolkit]=no
    SCAN[gpu_model]="" SCAN[gpu_driver]=""
    if gpu_present; then
        out=$(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits 2>/dev/null || true)
        while IFS=',' read -r name mem driver; do
            [ -n "$name" ] || continue
            n=$((n + 1))
            mem="${mem// /}"
            if [[ "$mem" =~ ^[0-9]+$ ]] && [ "$mem" -gt "$vram" ]; then
                vram=$mem
                SCAN[gpu_model]=$name
                SCAN[gpu_driver]="${driver// /}"
            fi
        done <<< "$out"
        SCAN[gpu]=nvidia SCAN[gpu_count]=$n SCAN[gpu_vram_mb]=$vram SCAN[gpu_device]=yes
        if runtime_chosen && [ "$(runtime_status)" = ok ] && gpu_ready; then SCAN[gpu_toolkit]=yes; fi
    elif [ "${SCAN[gpu_device]}" = yes ]; then
        SCAN[gpu]=nvidia-no-driver
    elif _scan_other_gpu; then
        SCAN[gpu]=other
    fi
}

_scan_os() {
    local id="" version="" line
    if [ -r "$_SCAN_ROOT/etc/os-release" ]; then
        while IFS= read -r line; do
            case "$line" in
                ID=*) id="${line#ID=}"; id="${id//\"/}" ;;
                VERSION_ID=*) version="${line#VERSION_ID=}"; version="${version//\"/}" ;;
            esac
        done < "$_SCAN_ROOT/etc/os-release"
    fi
    SCAN[os_id]="${id:-unknown}"
    SCAN[os_version]="${version:-unknown}"
    SCAN[os_supported]=no
    if [ "$id" = ubuntu ] && [[ "$version" =~ ^([0-9]+)\.([0-9]+) ]] \
        && [ $((10#${BASH_REMATCH[1]} * 100 + 10#${BASH_REMATCH[2]})) -ge 2404 ]; then
        SCAN[os_supported]=yes
    fi
    SCAN[kernel]=$(uname -r 2>/dev/null || echo unknown)
    SCAN[cgroup_v2]=no
    [ -f "$_SCAN_ROOT/sys/fs/cgroup/cgroup.controllers" ] && SCAN[cgroup_v2]=yes
    SCAN[systemd]=$(systemctl --version 2>/dev/null | awk 'NR == 1 { print $2 }' || true)
    [ -n "${SCAN[systemd]}" ] || SCAN[systemd]=unknown
}

# Provider from DMI strings only: no network calls. Some providers (often
# Linode and Hostinger) look like plain QEMU and stay "unknown-vm".
_scan_provider() {
    local virt vendor product asset
    virt=$(systemd-detect-virt 2>/dev/null || true)
    SCAN[virt]="${virt:-unknown}"
    vendor=$(_scan_read /sys/class/dmi/id/sys_vendor)
    product=$(_scan_read /sys/class/dmi/id/product_name)
    asset=$(_scan_read /sys/class/dmi/id/chassis_asset_tag)
    case "$vendor|$product|$asset" in
        *"Amazon EC2"*) SCAN[provider]=aws ;;
        "Google|"* | *"Google Compute Engine"*) SCAN[provider]=gcp ;;
        *7783-7084-3265-9085-8269-3286-77) SCAN[provider]=azure ;;
        *DigitalOcean*) SCAN[provider]=digitalocean ;;
        *Hetzner*) SCAN[provider]=hetzner ;;
        *Linode* | *Akamai*) SCAN[provider]=akamai ;;
        *Hostinger*) SCAN[provider]=hostinger ;;
        *)
            case "${SCAN[virt]}" in
                none) SCAN[provider]=bare-metal ;;
                unknown) SCAN[provider]=unknown ;;
                *) SCAN[provider]=unknown-vm ;;
            esac ;;
    esac
}

# Not reachable from the internet: RFC 1918, carrier-grade NAT (also Tailscale),
# loopback and link-local.
_ipv4_private() {
    case "$1" in
        10.* | 127.* | 192.168.* | 169.254.*) return 0 ;;
        172.1[6-9].* | 172.2[0-9].* | 172.3[01].*) return 0 ;;
        100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*) return 0 ;;
    esac
    return 1
}

_scan_network() {
    local _n iface family addr _rest public4="" public6="" private=""
    while read -r _n iface family addr _rest; do
        case "$iface" in lo | docker* | br-* | veth* | podman* | cni* | virbr* | tailscale*) continue ;; esac
        addr="${addr%/*}"
        case "$family" in
            inet)
                if _ipv4_private "$addr"; then private+="${private:+,}$addr"
                else public4+="${public4:+,}$addr"; fi ;;
            inet6)
                # Global unicast is 2000::/3; the rest is local.
                [[ "$addr" == [23]* ]] && public6+="${public6:+,}$addr" ;;
        esac
    done < <(ip -o addr show scope global 2>/dev/null || true)
    SCAN[public_ipv4]=$public4 SCAN[public_ipv6]=$public6 SCAN[private_ips]=$private

    SCAN[tailscale]=no SCAN[tailscale_ip]=""
    if command -v tailscale &>/dev/null; then
        SCAN[tailscale]=yes
        SCAN[tailscale_ip]=$(tailscale ip -4 2>/dev/null | head -1 || true)
    fi

    SCAN[ufw]=not-installed
    if [ -r "$_SCAN_ROOT/etc/ufw/ufw.conf" ]; then
        SCAN[ufw]=disabled
        grep -qi '^ENABLED=yes' "$_SCAN_ROOT/etc/ufw/ufw.conf" && SCAN[ufw]=enabled
    fi
    SCAN[ports_listening]=$(ss -lntH 2>/dev/null \
        | awk '{ n = split($4, a, ":"); print a[n] }' | sort -un | paste -sd, - || true)
}

# Free GB on the filesystem holding a path that may not exist yet.
_scan_free_gb() {
    local dir="$1" gb
    while [ ! -e "$dir" ] && [ "$dir" != / ]; do dir=$(dirname "$dir"); done
    gb=$(df -Pk "$dir" 2>/dev/null | awk 'NR == 2 { print int($4 / 1048576) }' || true)
    echo "${gb:-unknown}"
}

# "1.5GiB" or "300MB" (the first half of a stats MemUsage value) in whole MB.
_scan_to_mb() {
    awk -v v="$1" 'BEGIN {
        n = v + 0; u = v; sub(/^[0-9.]+/, "", u); u = tolower(substr(u, 1, 1))
        if (u == "g") n *= 1024; else if (u == "k") n /= 1024
        else if (u == "t") n *= 1048576; else if (u == "b") n /= 1048576
        printf "%d", n + 0.5 }'
}

# The runtime, its storage, what the lab's containers use and what's installed.
_scan_lab() {
    local root="" stack svc name usage total=0
    local -a svcs found_stacks=()
    local -A lab=()

    SCAN[runtime]=none SCAN[runtime_version]="" SCAN[ram_lab_mb]=0 SCAN[stacks_installed]=""
    if runtime_chosen; then
        SCAN[runtime]=$AI_ENGINEERING_LAB_RUNTIME
        SCAN[runtime_version]=$(runtime_version "$AI_ENGINEERING_LAB_RUNTIME")
        refresh_states --no-sudo
    fi

    if runtime_chosen && [ "$STATES_KNOWN" = true ]; then
        if is_docker; then
            root=$(engine info --format '{{.DockerRootDir}}' 2>/dev/null || true)
        else
            root=$(engine info --format '{{.Store.GraphRoot}}' 2>/dev/null || true)
        fi
        for stack in "${STACK_ORDER[@]}"; do
            IFS=',' read -ra svcs <<< "${STACK_SERVICES[$stack]}"
            local found=false
            for svc in "${svcs[@]}"; do
                [ -n "${SVC_STATE[$svc]:-}" ] || continue
                found=true
                lab[${svc%.service}]=1
            done
            [ "$found" = true ] && found_stacks+=("$stack")
        done
        SCAN[stacks_installed]=$(IFS=,; echo "${found_stacks[*]:-}")
        if [ ${#lab[@]} -gt 0 ]; then
            while read -r name usage _; do
                [ -n "$name" ] && [ -n "${lab[$name]:-}" ] || continue
                total=$((total + $(_scan_to_mb "$usage")))
            done < <(engine stats --no-stream --format '{{.Name}} {{.MemUsage}}' 2>/dev/null || true)
        fi
        SCAN[ram_lab_mb]=$total
    elif runtime_chosen; then
        SCAN[stacks_installed]=unknown
        SCAN[ram_lab_mb]=unknown
    fi

    if [ -z "$root" ]; then
        if runtime_chosen && is_docker && [ "${DOCKER_MODE:-}" != rootless ]; then root=/var/lib/docker
        elif runtime_chosen && is_docker; then root="$HOME/.local/share/docker"
        else root="$HOME/.local/share/containers"; fi
    fi
    SCAN[disk_free_storage_gb]=$(_scan_free_gb "$root")
    SCAN[disk_free_home_gb]=$(_scan_free_gb "$HOME")
}

# Fill SCAN from this machine.
scan_server() {
    local model v
    SCAN=()
    SCAN[format]=$SERVER_PROFILE_FORMAT
    SCAN[scanned_at]=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    SCAN[scanned_epoch]=$(date +%s)
    SCAN[arch]=$(_scan_arch)
    SCAN[cpus]=$(_scan_cpus)
    model=$(awk -F': *' '/^model name/ { print $2; exit }' "$_SCAN_ROOT/proc/cpuinfo" 2>/dev/null || true)
    SCAN[cpu_model]=${model:-unknown}
    v=$(_scan_meminfo MemTotal); SCAN[ram_total_mb]=${v:-unknown}
    v=$(_scan_meminfo MemAvailable); SCAN[ram_available_mb]=${v:-unknown}
    v=$(_scan_meminfo SwapTotal); SCAN[swap_mb]=${v:-unknown}
    _scan_gpu
    _scan_os
    _scan_provider
    _scan_network
    _scan_lab
}

# SCAN as profile lines. Control characters can't add lines to the file.
server_profile_print() {
    local key
    for key in "${SERVER_PROFILE_KEYS[@]}"; do
        printf '%s=%s\n' "$key" "${SCAN[$key]//[[:cntrl:]]/ }"
    done
}

server_profile_json() {
    local key v sep=""
    printf '{'
    for key in "${SERVER_PROFILE_KEYS[@]}"; do
        v="${SCAN[$key]//[[:cntrl:]]/ }"
        if [[ "$v" =~ ^(0|[1-9][0-9]*)$ ]]; then
            printf '%s"%s":%s' "$sep" "$key" "$v"
        else
            v="${v//\\/\\\\}"
            v="${v//\"/\\\"}"
            printf '%s"%s":"%s"' "$sep" "$key" "$v"
        fi
        sep=,
    done
    printf '}\n'
}

server_profile_save() {
    local tmp
    mkdir -p "$(dirname "$AI_ENGINEERING_LAB_PROFILE")" || return 1
    tmp=$(mktemp "$AI_ENGINEERING_LAB_PROFILE.XXXXXX") || return 1
    if server_profile_print > "$tmp" && mv "$tmp" "$AI_ENGINEERING_LAB_PROFILE"; then return 0; fi
    rm -f "$tmp"
    return 1
}

# server_profile_get <key> [file]
server_profile_get() {
    local key="$1" file="${2:-$AI_ENGINEERING_LAB_PROFILE}" line
    [ -r "$file" ] || return 1
    while IFS= read -r line; do
        if [[ "$line" == "$key="* ]]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done < "$file"
    return 1
}

# "ok", "missing", or "stale <why>". Reads only /proc, /sys and the profile.
server_profile_status() {
    local epoch recorded now_value diff
    [ -r "$AI_ENGINEERING_LAB_PROFILE" ] || { echo missing; return 0; }
    [ "$(server_profile_get format || true)" = "$SERVER_PROFILE_FORMAT" ] \
        || { echo "stale made by another version"; return 0; }
    epoch=$(server_profile_get scanned_epoch || true)
    [[ "$epoch" =~ ^[0-9]+$ ]] || { echo "stale unreadable"; return 0; }
    if [ $((($(date +%s) - epoch) / 86400)) -ge "$SERVER_PROFILE_MAX_AGE_DAYS" ]; then
        echo "stale older than $SERVER_PROFILE_MAX_AGE_DAYS days"; return 0
    fi
    [ "$(server_profile_get arch || true)" = "$(_scan_arch)" ] || { echo "stale CPU architecture changed"; return 0; }
    [ "$(server_profile_get cpus || true)" = "$(_scan_cpus)" ] || { echo "stale CPU count changed"; return 0; }
    recorded=$(server_profile_get ram_total_mb || true)
    now_value=$(_scan_meminfo MemTotal)
    if [[ "$recorded" =~ ^[0-9]+$ && "$now_value" =~ ^[0-9]+$ ]]; then
        diff=$((now_value - recorded))
        [ "$diff" -ge 0 ] || diff=$((-diff))
        [ $((diff * 100)) -le $((recorded * SERVER_PROFILE_RAM_DRIFT_PCT)) ] || { echo "stale RAM changed"; return 0; }
    fi
    [ "$(server_profile_get gpu_device || true)" = "$(_scan_gpu_device)" ] || { echo "stale GPU changed"; return 0; }
    echo ok
}
