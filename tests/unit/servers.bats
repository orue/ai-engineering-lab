#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # lib snippets expand in the library shell; bats subshells
# The server registry: reading, writing, the older layout in
# .ai-engineering-lab.conf, taking a copy from another server and copying it
# to the others (ssh is stubbed).

load ../helpers

setup() { sandbox_setup; }

registry() { echo "$HOME/.config/ai-engineering-lab/servers"; }

# write_registry_file <line>... — the registry file, as given.
write_registry_file() {
    mkdir -p "$(dirname "$(registry)")"
    printf '%s\n' "$@" > "$(registry)"
}

# A registry with three servers, alpha being this machine.
three_servers() {
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    write_registry_file 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'server gamma 10.0.0.3 admin /home/admin/lab' \
        'stack postgresql beta' \
        'stack monitoring alpha'
}

# An incoming registry file at $1 with serial $2 (default: alpha, beta).
incoming() {
    local file="$1" serial="$2"; shift 2
    printf '%s\n' "serial $serial" \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        "$@" > "$file"
}

# ── Reading ───────────────────────────────────────────────────

@test "parse_registry: loads servers, stacks and the serial" {
    three_servers
    run lib 'parse_registry "$1"
        echo "$REGISTRY_SERIAL ${SERVER_NAMES[*]}"
        echo "${SERVER_ADDR[gamma]} ${SERVER_SSH_USER[gamma]} ${SERVER_REPO[gamma]}"
        echo "$(server_of_stack postgresql) $(stacks_on_server alpha) [$(server_of_stack dashboard)]"' "$(registry)"
    assert_success
    assert_output "4 alpha beta gamma
10.0.0.3 admin /home/admin/lab
beta monitoring []"
}

@test "parse_registry: ignores comments, blank lines and CRLF" {
    write_registry_file '# comment' '' $'serial 1\r' 'server a 10.0.0.1 u /r'
    run lib 'parse_registry "$1"; echo "$REGISTRY_SERIAL ${SERVER_ADDR[a]}"' "$(registry)"
    assert_success
    assert_output "1 10.0.0.1"
}

@test "parse_registry: rejects a wrong file and loads nothing" {
    local -a cases=(
        "no 'serial' line|server a 10.0.0.1 u /r"
        "expected one 'serial|serial 0|server a 10.0.0.1 u /r"
        "expected one 'serial|serial 1|serial 2|server a 10.0.0.1 u /r"
        "no servers|serial 1"
        "listed twice|serial 1|server a 10.0.0.1 u /r|server a 10.0.0.2 u /r"
        "same address|serial 1|server a 10.0.0.1 u /r|server b 10.0.0.1 u /r"
        "bad repo path|serial 1|server a 10.0.0.1 u r"
        "bad repo path|serial 1|server a 10.0.0.1 u /r;reboot"
        "bad address|serial 1|server a 10.0.0.1;x u /r"
        "expected 'server|serial 1|server a 10.0.0.1 u /my repo"
        "placed twice|serial 1|server a 10.0.0.1 u /r|stack postgresql a|stack postgresql a"
        "isn't a listed server|serial 1|server a 10.0.0.1 u /r|stack postgresql b"
        "unknown entry|serial 1|server a 10.0.0.1 u /r|host a"
    )
    local c msg
    local -a lines
    for c in "${cases[@]}"; do
        msg="${c%%|*}"
        IFS='|' read -ra lines <<< "${c#*|}"
        write_registry_file "${lines[@]}"
        run lib 'parse_registry "$1" || echo "rc=$? servers=${#SERVER_NAMES[@]} serial=$REGISTRY_SERIAL"' "$(registry)"
        assert_output_contains "$msg"
        assert_output_contains "rc=1 servers=0 serial=0"
    done
}

@test "load_config: no settings means a single server, everything local" {
    run lib 'load_config || echo none; is_local_stack postgresql && echo local; get_stack_host postgresql'
    assert_output "none
local
localhost"
}

@test "load_config: the registry makes it multi-server and decides what is local" {
    three_servers
    run lib 'load_config; echo "$DEPLOYMENT_MODE $THIS_SERVER $REGISTRY_SOURCE"
        for s in postgresql monitoring dashboard; do
            if is_local_stack "$s"; then echo "$s local"; else echo "$s $(get_stack_host "$s")"; fi
        done'
    assert_success
    assert_output "multi alpha file
postgresql 10.0.0.2
monitoring local
dashboard localhost"
}

@test "load_config: reads the older layout from .ai-engineering-lab.conf" {
    write_conf DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=2 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgresql,monitoring \
        SERVER_2_NAME=beta SERVER_2_IP=10.0.0.2 SERVER_2_STACKS=monitoring,dashboard
    run lib 'load_config; echo "$REGISTRY_SOURCE $REGISTRY_SERIAL ${SERVER_NAMES[*]}"
        echo "$(server_of_stack monitoring) $(server_of_stack dashboard) ${SERVER_SSH_USER[beta]} ${SERVER_REPO[beta]}"'
    assert_success
    assert_output "legacy 0 alpha beta
alpha beta tester $REPO_ROOT"
}

@test "load_config: the registry wins over older layout keys, which don't linger" {
    three_servers
    write_conf SERVER_COUNT=1 SERVER_1_NAME=old SERVER_1_IP=1.1.1.1 SERVER_1_STACKS=postgresql
    run lib 'load_config; load_config; echo "$REGISTRY_SOURCE $(server_of_stack postgresql)"'
    assert_output "file beta"
}

@test "load_config: an unreadable registry is reported, and nothing is local" {
    write_conf 'THIS_SERVER="alpha"'
    write_registry_file 'serial 1' 'server alpha bad;addr u /r'
    run lib 'load_config; echo "$DEPLOYMENT_MODE [$REGISTRY_SOURCE] $REGISTRY_ERROR"
        is_local_stack postgresql || echo "not local"'
    assert_success
    assert_output_contains "multi [] "
    assert_output_contains "bad address"
    assert_output_contains "not local"
}

# ── Writing ───────────────────────────────────────────────────

@test "write_registry: raises the serial and converts the older layout" {
    write_conf 'RUNTIME="podman"' DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=2 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgresql \
        SERVER_2_NAME=beta SERVER_2_IP=10.0.0.2 SERVER_2_STACKS=
    run lib 'load_config; registry_place_stack dashboard beta; write_registry; echo "$REGISTRY_SERIAL"'
    assert_success
    assert_output "1"
    assert_equal "$(grep -v '^#' "$(registry)")" "serial 1
server alpha 10.0.0.1 tester $REPO_ROOT
server beta 10.0.0.2 tester $REPO_ROOT
stack postgresql alpha
stack dashboard beta"
    assert_equal "$(cat "$(conf_file)")" 'RUNTIME="podman"
DEPLOYMENT_MODE="multi"
THIS_SERVER=alpha'
}

@test "write_registry: keeps stacks this version doesn't know" {
    three_servers
    echo 'stack future-stack gamma' >> "$(registry)"
    run lib 'load_config; write_registry'
    assert_success
    assert_file_contains "$(registry)" "serial 5"
    assert_file_contains "$(registry)" "stack future-stack gamma"
}

@test "registry_set_server: refuses values that could break an SSH command" {
    run lib 'registry_set_server a "10.0.0.1" u "/srv/lab; rm -rf ~" || echo refused'
    assert_output_contains "refused"
    run lib 'registry_set_server "a b" 10.0.0.1 u /r || echo refused'
    assert_output_contains "refused"
    run lib 'registry_set_server a 10.0.0.1 "$(id)" /r || echo refused'
    assert_output_contains "refused"
    run lib 'registry_set_server a 10.0.0.1 u /r; registry_set_server b 10.0.0.1 u /r || echo refused'
    assert_output_contains "a already has the address 10.0.0.1"
}

@test "registry_place_stack: needs a listed server; empty takes it off" {
    run lib 'registry_set_server a 10.0.0.1 u /r
        registry_place_stack postgresql nope || echo refused
        registry_place_stack postgresql a; echo "[$(server_of_stack postgresql)]"
        registry_place_stack postgresql; echo "[$(server_of_stack postgresql)]"'
    assert_success
    assert_output "No server named 'nope'
refused
[a]
[]"
}

# ── Taking a copy from another server ─────────────────────────

@test "receive_registry: takes a newer copy, records this server and POSTGRES_HOST" {
    write_conf 'DEPLOYMENT_MODE="multi"' 'THIS_SERVER="beta"'
    write_registry_file 'serial 2' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    write_env 'POSTGRES_PASSWORD=x' '# POSTGRES_HOST=10.0.0.x'
    incoming "$BATS_TEST_TMPDIR/in" 3 'stack postgresql alpha'
    run lib 'receive_registry "$1" beta' "$BATS_TEST_TMPDIR/in"
    assert_success
    assert_output_contains "updated to serial 3"
    run cmp "$BATS_TEST_TMPDIR/in" "$(registry)"
    assert_success
    assert_file_contains "$(env_file)" "POSTGRES_HOST=10.0.0.1"
    assert_equal "$(get_conf_this)" "beta"
}
get_conf_this() { grep '^THIS_SERVER=' "$(conf_file)" | tail -1 | cut -d'"' -f2; }

@test "receive_registry: a server without settings joins as the named server" {
    incoming "$BATS_TEST_TMPDIR/in" 1
    run lib 'receive_registry "$1" beta' "$BATS_TEST_TMPDIR/in"
    assert_success
    assert_equal "$(get_conf_this)" "beta"
    assert_file_contains "$(conf_file)" 'DEPLOYMENT_MODE="multi"'
}

@test "receive_registry: refuses an older copy and changes nothing" {
    three_servers
    incoming "$BATS_TEST_TMPDIR/in" 3
    local before; before=$(snapshot)
    run lib 'receive_registry "$1" alpha' "$BATS_TEST_TMPDIR/in"
    assert_failure 3
    assert_output_contains "newer registry (serial 4 > 3)"
    assert_equal "$(snapshot)" "$before"
}

@test "receive_registry: the same copy is current; a different one with its serial conflicts" {
    three_servers
    cp "$(registry)" "$BATS_TEST_TMPDIR/same"
    run lib 'receive_registry "$1" alpha' "$BATS_TEST_TMPDIR/same"
    assert_success
    assert_output "already current (serial 4)"

    incoming "$BATS_TEST_TMPDIR/other" 4
    local before; before=$(snapshot)
    run lib 'receive_registry "$1" alpha' "$BATS_TEST_TMPDIR/other"
    assert_failure 4
    assert_output_contains "same serial 4"
    assert_equal "$(snapshot)" "$before"
}

@test "receive_registry: refuses to make this server another one" {
    three_servers
    incoming "$BATS_TEST_TMPDIR/in" 9
    local before; before=$(snapshot)
    run lib 'receive_registry "$1" beta' "$BATS_TEST_TMPDIR/in"
    assert_failure 5
    assert_output_contains "this machine is 'alpha', not 'beta'"
    assert_equal "$(snapshot)" "$before"
}

@test "receive_registry: refuses an invalid copy or one that doesn't list the server" {
    three_servers
    local before; before=$(snapshot)
    printf 'serial 9\nserver alpha 10.0.0.1 ops /srv/lab\nstack postgresql nowhere\n' > "$BATS_TEST_TMPDIR/bad"
    run lib 'receive_registry "$1" alpha' "$BATS_TEST_TMPDIR/bad"
    assert_failure 1
    assert_output_contains "Rejected:"
    incoming "$BATS_TEST_TMPDIR/in" 9
    run lib 'receive_registry "$1" gamma' "$BATS_TEST_TMPDIR/in"
    assert_failure 1
    assert_output_contains "'gamma' isn't in this registry"
    assert_equal "$(snapshot)" "$before"
}

@test "sync-servers.sh --receive reads the registry from stdin" {
    incoming "$BATS_TEST_TMPDIR/in" 1
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --receive alpha < "$BATS_TEST_TMPDIR/in"
    assert_success
    assert_output_contains "updated to serial 1"
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --receive 'alpha;id' < "$BATS_TEST_TMPDIR/in"
    assert_failure 1
}

@test "sync-servers.sh --print prints the registry, or fails without one" {
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --print
    assert_failure 1
    three_servers
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --print
    assert_success
    assert_output "$(cat "$(registry)")"
}

# ── Copying to the other servers ──────────────────────────────

@test "push_registry: sends the file to every other server over SSH" {
    three_servers
    # shellcheck disable=SC2016  # runs in the stub
    stub ssh 'cat > "$STUB_LOG.stdin.${*: -2:1}"; echo "updated to serial 4"'
    run lib 'push_registry'
    assert_success
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=5 ops@10.0.0.2 cd /srv/lab && ./scripts/sync-servers.sh --receive beta"
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=5 admin@10.0.0.3 cd /home/admin/lab && ./scripts/sync-servers.sh --receive gamma"
    refute_called "10.0.0.1"
    assert_output_contains "beta: updated to serial 4"
}

@test "push_registry: records the servers it couldn't reach, until a later push does" {
    three_servers
    # shellcheck disable=SC2016  # runs in the stub
    stub ssh 'cat >/dev/null; case "$*" in *gamma*) echo "ssh: connect to host 10.0.0.3: No route" >&2; exit 255 ;; esac; echo ok'
    run lib 'push_registry'
    assert_failure 1
    assert_output_contains "gamma: ssh: connect to host 10.0.0.3: No route"
    assert_file_contains "$(state_file)" "REGISTRY_UNSYNCED=gamma"

    stub ssh 'cat >/dev/null; echo ok'
    run lib 'push_registry'
    assert_success
    run grep REGISTRY_UNSYNCED "$(state_file)"
    assert_failure
}

@test "push_registry: refuses without a registry file" {
    write_conf DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=1 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgresql
    stub ssh
    run lib 'push_registry'
    assert_failure 1
    refute_called "ssh"
}
