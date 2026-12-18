#!/usr/bin/env bats
# Placing stacks across servers from their profiles, and the ports needed
# between them. Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    export PROFILES="$HOME/.config/ai-engineering-lab/server-profiles"
    mkdir -p "$PROFILES"
}

# server_profile <name> <cpus> <total MB> [key=value]... — an idle machine.
server_profile() {
    local file="$PROFILES/$1" cpus="$2" ram="$3" kv
    printf '%s\n' format=1 "cpus=$cpus" "ram_total_mb=$ram" "ram_available_mb=$ram" ram_lab_mb=0 \
        swap_mb=0 disk_free_storage_gb=500 arch=x86_64 os_supported=yes gpu=none stacks_installed= > "$file"
    shift 3
    for kv in "$@"; do
        sed -i "/^${kv%%=*}=/d" "$file"
        echo "$kv" >> "$file"
    done
}

# two or three servers in the registry arrays, then the given code.
with_servers() { # with_servers "<names>" <snippet>
    lib "SERVER_NAMES=($1); STACK_SERVER=()
        i=0; for n in $1; do i=\$((i + 1)); SERVER_ADDR[\$n]=10.0.0.\$i; SERVER_SSH_USER[\$n]=ops; SERVER_REPO[\$n]=/srv/lab; done
        $2"
}

proposal='propose_placement; for s in "${STACK_ORDER[@]}"; do echo "$s=${PLACE[$s]:-}"; done'

@test "a GPU server gets the stacks that use a GPU" {
    server_profile data 8 32768
    server_profile gpu 8 32768 gpu=nvidia
    run with_servers "data gpu" "$proposal"
    assert_success
    assert_output_contains "llm=gpu"
    assert_output_contains "jupyter=gpu"
}

@test "two equal servers share the stacks instead of one taking them all" {
    server_profile one 8 32768
    server_profile two 8 32768
    run with_servers "one two" "$proposal"
    assert_success
    assert_output_contains "=one"
    assert_output_contains "=two"
}

@test "a larger server takes more, but not everything" {
    server_profile big 16 65536
    server_profile small 8 16384
    run with_servers "big small" "$proposal"
    assert_success
    assert_output_contains "=small"
    [ "$(grep -c '=big$' <<< "$output")" -gt "$(grep -c '=small$' <<< "$output")" ]
}

@test "the reason names the room left" {
    server_profile one 8 32768
    server_profile two 8 32768
    run with_servers "one two" 'propose_placement; echo "${PLACE_WHY[postgres]}"'
    assert_output_contains "most room left ("
}

@test "rebalancing moves placed stacks that aren't installed, and keeps installed ones" {
    server_profile big 16 65536 stacks_installed=postgres
    server_profile small 16 65536
    run with_servers "big small" 'for s in "${STACK_ORDER[@]}"; do STACK_SERVER[$s]=big; done
        PLACE_REBALANCE=true; '"$proposal"
    assert_success
    assert_output_contains "postgres=big"
    assert_output_contains "=small"
}

@test "rebalancing keeps what is placed on a server whose installed stacks are unknown" {
    server_profile big 16 65536 stacks_installed=unknown
    server_profile small 16 65536
    run with_servers "big small" 'STACK_SERVER[llm]=big; PLACE_REBALANCE=true; '"$proposal"
    assert_output_contains "llm=big"
}

@test "the picker names the server a stack runs on" {
    run lib 'declare -A REC_VERDICT=([llm]=elsewhere [jupyter]=fits); STACK_SERVER[llm]=ziggy
        rec_group_short llm; rec_group_short jupyter'
    assert_output_contains "On ziggy"
    assert_output_contains "Also fits"
}

@test "installed and already placed stacks stay" {
    server_profile big 16 65536
    server_profile small 4 8192 stacks_installed=postgres
    run with_servers "big small" "STACK_SERVER[dashboard]=small; $proposal"
    assert_success
    assert_output_contains "postgres=small"
    assert_output_contains "dashboard=small"
    assert_output_contains "llm=big"
}

@test "three servers of mixed architecture: only usable ones are chosen" {
    server_profile arm 4 8192 arch=aarch64
    server_profile x86 4 16384
    server_profile old 16 65536 os_supported=no
    run with_servers "arm x86 old" "$proposal"
    assert_success
    refute_output_contains "=old"
    assert_output_contains "llm=x86"
}

@test "a server without a profile gets nothing new, and what fits nowhere is not placed" {
    server_profile tiny 1 2048
    run with_servers "tiny unscanned" "$proposal"
    assert_success
    refute_output_contains "=unscanned"
    assert_output_contains $'llm=\n'
}

@test "ports between servers come only from calls that cross them" {
    run with_servers "a b" 'STACK_SERVER=([postgres]=a [llm]=b [jupyter]=b [dashboard]=a [object-storage]=a); cross_server_ports'
    assert_success
    assert_output $'a b 3900\na b 5432'
}

@test "firewall rules name the other server's address; other servers' are only printed" {
    stub ufw
    stub sudo
    run with_servers "a b" 'THIS_SERVER=a; STACK_SERVER=([postgres]=a [llm]=b [jupyter]=a)
        ui_confirm() { return 0; }; offer_cross_server_ports'
    assert_success
    assert_output_contains "on b:  sudo ufw allow from 10.0.0.1 to any port 4000"
    assert_called "sudo ufw allow from 10.0.0.2 to any port 5432 proto tcp comment ai-engineering-lab: from b"
    refute_called "10.0.0.1 to any port 4000"
}

@test "declining adds no rule" {
    stub ufw
    stub sudo
    run with_servers "a b" 'THIS_SERVER=a; STACK_SERVER=([postgres]=a [llm]=b)
        ui_confirm() { return 1; }; offer_cross_server_ports'
    assert_success
    refute_called "sudo"
}

@test "a server's scan is fetched over SSH, and a bad answer drops the old one" {
    stub ssh 'printf "%s\n" format=1 ram_total_mb=8192 cpus=4'
    run with_servers "a b" 'THIS_SERVER=a; fetch_server_profile b'
    assert_success
    assert_called "cd /srv/lab && ./scripts/scan-server.sh --profile"
    assert_file_contains "$PROFILES/b" ram_total_mb=8192

    stub ssh 'echo "bash: no such file"'
    run with_servers "a b" 'THIS_SERVER=a; fetch_server_profile b'
    assert_failure
    [ ! -e "$PROFILES/b" ]
}

@test "a core stack is placed before an optional one that would take its room" {
    server_profile one 8 16000
    run with_servers one 'recommend_stacks "$PROFILES/one" "" ""
        PLACEABLE_STACKS=(jupyter postgres)
        STACK_TIER[jupyter]=optional STACK_TIER[postgres]=minimum
        STACK_RAM_MB[jupyter]=$((REC_BUDGET_MB - 100)) STACK_RAM_MB[postgres]=200
        '"$proposal"
    assert_success
    assert_output_contains "postgres=one"
    refute_output_contains "jupyter=one"
}

@test "two servers of mixed architecture: everything placed, dependencies satisfied" {
    server_profile x86 4 16000
    server_profile arm 4 16000 arch=aarch64
    run with_servers "x86 arm" "$proposal"
    assert_success
    local s
    for s in postgres object-storage llm jupyter dashboard; do
        [[ "$output" =~ "$s="(x86|arm) ]] || { echo "$s not placed: $output"; return 1; }
    done
}

@test "stacks_elsewhere lists only stacks placed on another server; stacks_unplaced those on none" {
    write_conf 'THIS_SERVER="one"' 'DEPLOYMENT_MODE="multi"'
    printf '%s\n' 'serial 1' 'server one 10.0.0.1 ops /srv/lab' 'server two 10.0.0.2 ops /srv/lab' \
        'stack postgres two' 'stack llm one' > "$HOME/.config/ai-engineering-lab/servers"
    run lib 'echo "elsewhere=$(stacks_elsewhere)"; echo "unplaced=$(stacks_unplaced)"'
    assert_output_contains "elsewhere=postgres"
    refute_output_contains "elsewhere=postgres,"
    assert_output_contains "unplaced=object-storage"
    refute_output_contains "unplaced=postgres"
    [ -z "$(grep '^unplaced=' <<< "$output" | grep -w llm || true)" ]
}

@test "single-server mode has no unplaced stacks" {
    run lib 'echo "[$(stacks_unplaced)]"'
    assert_output "[]"
}

@test "the load overview shows each server's RAM and flags one that is over" {
    server_profile big 16 32768
    server_profile small 8 8192
    run with_servers "big small" 'THIS_SERVER=small
        for s in postgres llm jupyter langfuse pipelines; do STACK_SERVER[$s]=small; done
        placement_load_overview; echo "max=$LOAD_FREE_MAX_SERVER"'
    assert_success
    assert_output_contains "small"
    assert_output_contains "over by"
    assert_output_contains "← this server"
    assert_output_contains "max=big"
    assert_output_contains "Spread the stacks"
}

@test "the load overview works on a proposal" {
    server_profile one 8 32768
    server_profile two 8 32768
    run with_servers "one two" 'propose_placement; placement_load_overview proposal'
    assert_success
    assert_output_contains "GB free"
    refute_output_contains "over by"
}

@test "a server without a scan is shown as unknown" {
    server_profile one 8 32768
    run with_servers "one two" 'placement_load_overview'
    assert_output_contains "not scanned"
}

@test "this server's own scan is used when no scan of it is saved" {
    server_profile one 8 32768
    mv "$PROFILES/one" "$BATS_TEST_TMPDIR/mine"
    server_profile two 8 32768
    run with_servers "one two" 'THIS_SERVER=one; AI_ENGINEERING_LAB_PROFILE='"$BATS_TEST_TMPDIR"'/mine
        server_profile_status() { echo ok; }
        placement_load_overview'
    assert_success
    refute_output_contains "one             not scanned"
    assert_output_contains "GB free"
}

@test "a missing scan is fetched only when asked to" {
    server_profile one 8 32768
    cp "$PROFILES/one" "$BATS_TEST_TMPDIR/src"
    rm "$PROFILES/one"
    run with_servers "one" 'fetch_server_profile() { cp "'"$BATS_TEST_TMPDIR"'/src" "$AI_ENGINEERING_LAB_SERVER_PROFILES/$1"; }
        placement_load_overview | grep -c "not scanned" || true
        PLACEMENT_FETCH_MISSING=true placement_load_overview | grep -c "GB free"'
    assert_output "1
1"
}

@test "with a server unscanned, 'no server has room' isn't claimed" {
    server_profile one 8 8192
    run with_servers "one two" 'recommend_stacks "$PROFILES/one" - "" "" lakehouse
        placement_load_overview >/dev/null
        _rec_unplaced_note lakehouse'
    assert_output_contains "two isn't scanned"
    refute_output_contains "no server has that free"
}

@test "stacks placed on other servers are grouped under their server" {
    server_profile azul 8 32768
    run with_servers "ziggy azul" 'THIS_SERVER=azul; STACK_SERVER[postgres]=ziggy; STACK_SERVER[llm]=ziggy
        recommend_stacks "$PROFILES/azul" - postgres,llm
        rec_overview | grep -A3 "Placed on"'
    assert_output_contains "Placed on ziggy: install them there"
    assert_output_contains "PostgreSQL"
}
