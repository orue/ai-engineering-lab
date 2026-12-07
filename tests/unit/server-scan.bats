#!/usr/bin/env bats
# The server scan: what it reads from a fixture machine, the saved profile and
# when that profile counts as out of date.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    export AI_ENGINEERING_LAB_SCAN_ROOT="$BATS_TEST_TMPDIR/machine"
    machine 8 16384
    stub uname 'case "${1:-}" in -m) echo x86_64 ;; -r) echo 6.8.0 ;; esac'
    stub df 'echo header; echo "disk 100000000 0 52428800 0% /"'
    stub systemctl 'echo "systemd 255"'
    stub systemd-detect-virt 'echo kvm'
    stub ip
    stub ss
}

# put <path on the fixture machine> <line>...
put() {
    local file="${AI_ENGINEERING_LAB_SCAN_ROOT:?}$1"
    mkdir -p "$(dirname "$file")"
    printf '%s\n' "${@:2}" > "$file"
}

# machine <cpus> <ram MB>
machine() {
    stub nproc "echo $1"
    put /proc/meminfo "MemTotal: $(($2 * 1024)) kB" "MemAvailable: $(($2 * 512)) kB" "SwapTotal: 0 kB"
    put /etc/os-release 'ID=ubuntu' 'VERSION_ID="24.04"'
}

no_sys() { rm -r "${AI_ENGINEERING_LAB_SCAN_ROOT:?}/sys"; }

value() { lib 'scan_server; echo "${SCAN[$1]}"' "$1"; }

@test "scan: CPU, memory, disk and OS of a plain machine" {
    run lib 'scan_server; for k in arch cpus ram_total_mb swap_mb disk_free_home_gb os_supported gpu runtime; do echo "$k=${SCAN[$k]}"; done'
    assert_success
    assert_output $'arch=x86_64\ncpus=8\nram_total_mb=16384\nswap_mb=0\ndisk_free_home_gb=50\nos_supported=yes\ngpu=none\nruntime=none'
}

@test "scan: older Ubuntu and other distributions are unsupported" {
    put /etc/os-release 'ID=ubuntu' 'VERSION_ID="22.04"'
    run value os_supported
    assert_output no
    put /etc/os-release 'ID=debian' 'VERSION_ID="13"'
    run value os_supported
    assert_output no
}

@test "scan: provider from DMI, else bare metal or an unknown VM" {
    run value provider
    assert_output unknown-vm
    put /sys/class/dmi/id/sys_vendor 'Hetzner'
    run value provider
    assert_output hetzner
    put /sys/class/dmi/id/sys_vendor 'Amazon EC2'
    run value provider
    assert_output aws
    put /sys/class/dmi/id/sys_vendor 'Microsoft Corporation'
    run value provider
    assert_output unknown-vm
    put /sys/class/dmi/id/chassis_asset_tag '7783-7084-3265-9085-8269-3286-77'
    run value provider
    assert_output azure
    no_sys
    stub systemd-detect-virt 'echo none; exit 1'
    run value provider
    assert_output bare-metal
}

@test "scan: public, private and ignored addresses" {
    stub ip 'cat <<OUT
2: eth0    inet 203.0.113.7/24 scope global eth0
2: eth0    inet 10.0.0.5/24 scope global eth0
2: eth0    inet6 2001:db8::7/64 scope global
2: eth0    inet6 fd00::5/64 scope global
3: docker0 inet 172.17.0.1/16 scope global docker0
4: eth1    inet 100.64.1.1/10 scope global eth1
OUT'
    run lib 'scan_server; echo "${SCAN[public_ipv4]}|${SCAN[public_ipv6]}|${SCAN[private_ips]}"'
    assert_output '203.0.113.7|2001:db8::7|10.0.0.5,100.64.1.1'
}

@test "scan: an NVIDIA GPU, with and without a driver" {
    put /sys/class/drm/card0/device/vendor 0x10de
    run value gpu
    assert_output nvidia-no-driver
    stub nvidia-smi 'case "$1" in -L) echo GPU0 ;; *) echo "RTX 4090, 24564, 550.1" ;; esac'
    run lib 'scan_server; echo "${SCAN[gpu]}|${SCAN[gpu_model]}|${SCAN[gpu_vram_mb]}|${SCAN[gpu_driver]}"'
    assert_output 'nvidia|RTX 4090|24564|550.1'
}

@test "scan: container memory units" {
    run lib 'for v in 1.5GiB 300MB 2048KiB 512B; do _scan_to_mb "$v"; echo; done'
    assert_output $'1536\n300\n2\n0'
}

@test "scan: only the lab's containers count towards its memory" {
    rootless_docker_host
    fake_runtime docker "" 'case "$1" in
        ps) printf "ailab-postgres\trunning\nother\trunning\n" ;;
        stats) printf "ailab-postgres 512MiB / 16GiB\nother 4GiB / 16GiB\n" ;;
    esac'
    run lib 'scan_server; echo "${SCAN[stacks_installed]}|${SCAN[ram_lab_mb]}"'
    assert_success
    assert_output 'postgres|512'
}

@test "the script saves a profile, prints JSON and writes nothing else" {
    run run_script scan-server.sh --json
    assert_success
    assert_output_contains '"ram_total_mb":16384'
    assert_output_contains '"provider":"unknown-vm"'
    assert_file_contains "$HOME/.config/ai-engineering-lab/server-profile" 'cpus=8'
    run find "$HOME" -type f
    assert_output "$HOME/.config/ai-engineering-lab/server-profile"
}

@test "the profile is parsed, not run" {
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf 'cpu_model=$(touch %s/pwned)\n' "$HOME" > "$HOME/.config/ai-engineering-lab/server-profile"
    run lib 'server_profile_get cpu_model'
    assert_success
    [ ! -e "$HOME/pwned" ]
}

@test "profile status: missing, ok, then stale for each change" {
    run lib server_profile_status
    assert_output missing
    run_script scan-server.sh > /dev/null
    run lib server_profile_status
    assert_output ok

    machine 4 16384
    run lib server_profile_status
    assert_output 'stale CPU count changed'
    machine 8 32768
    run lib server_profile_status
    assert_output 'stale RAM changed'
    machine 8 16000
    run lib server_profile_status
    assert_output ok

    put /sys/class/drm/card0/device/vendor 0x10de
    run lib server_profile_status
    assert_output 'stale GPU changed'
    no_sys

    sed -i "s/^scanned_epoch=.*/scanned_epoch=$(($(date +%s) - 31 * 86400))/" "$HOME/.config/ai-engineering-lab/server-profile"
    run lib server_profile_status
    assert_output 'stale older than 30 days'
}
