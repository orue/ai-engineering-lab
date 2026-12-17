#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # lib snippets expand in the library shell; bats subshells
# Managing the servers: the check against the other servers' copies of the
# registry, adding and removing servers (servers.sh), their status, and
# sync-servers.sh --force. ssh is a stub that answers as the servers under
# $REMOTES/<address>/ would.

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
    export REMOTES="$BATS_TEST_TMPDIR/remotes"
    mkdir -p "$REMOTES"
    # A remote answers --print with its "servers" file, --probe with its "probe"
    # file and takes --receive into "received". A missing file, or for --receive
    # a missing $REMOTES/<address>, means no answer.
    stub ssh 'host=""
for a in "$@"; do case "$a" in *@*) host="${a#*@}" ;; esac; done
d="$REMOTES/$host"
case "${*: -1}" in
    *--print) [ -f "$d/servers" ] || exit 255; cat "$d/servers" ;;
    *--probe) [ -f "$d/probe" ] || exit 255; cat "$d/probe" ;;
    *--receive*) [ -d "$d" ] || exit 255; cat > "$d/received"; echo "updated" ;;
    *) exit 255 ;;
esac'
}

registry() { echo "$HOME/.config/ai-engineering-lab/servers"; }

# alpha (this machine) and beta, serial 4; beta runs PostgreSQL.
two_servers() {
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    mkdir -p "$(dirname "$(registry)")"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'stack postgres beta' > "$(registry)"
}

# remote <address> [file content of its registry] — a server that answers.
remote() {
    mkdir -p "$REMOTES/$1"
    if [ $# -gt 1 ]; then printf '%s\n' "${@:2}" > "$REMOTES/$1/servers"; fi
}
# beta with the same copy as here.
beta_current() { remote 10.0.0.2; cp "$(registry)" "$REMOTES/10.0.0.2/servers"; }

# probe <address> <line>... — what servers.sh --probe prints there.
probe() { mkdir -p "$REMOTES/$1"; printf '%s\n' "${@:2}" > "$REMOTES/$1/probe"; }

servers() { bash "$REPO_ROOT/scripts/servers.sh" "$@" < /dev/null; }

# ── check_registry_current ────────────────────────────────────

@test "check_registry_current: same copies everywhere pass" {
    two_servers
    beta_current
    run lib 'load_config; check_registry_current; echo "highest $REGISTRY_HIGHEST_SERIAL"'
    assert_success
    assert_output "highest 4"
}

@test "check_registry_current: an older copy elsewhere passes; it takes the new one later" {
    two_servers
    remote 10.0.0.2 'serial 2' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run lib 'load_config; check_registry_current'
    assert_success
}

@test "check_registry_current: a newer copy elsewhere is refused" {
    two_servers
    remote 10.0.0.2 'serial 7' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run lib 'load_config; check_registry_current || echo "refused, highest $REGISTRY_HIGHEST_SERIAL"'
    assert_output_contains "beta has a newer server list (serial 7, here 4)"
    assert_output_contains "Run ./scripts/sync-servers.sh on beta"
    assert_output_contains "refused, highest 7"
}

@test "check_registry_current: a different copy with the same serial is refused" {
    two_servers
    remote 10.0.0.2 'serial 4' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run lib 'load_config; check_registry_current || echo refused'
    assert_output_contains "same serial 4"
    assert_output_contains "sync-servers.sh --force"
    assert_output_contains "refused"
}

@test "check_registry_current: a server that can't be read is only noted" {
    two_servers
    run lib 'load_config; check_registry_current'
    assert_success
    assert_output_contains "beta: its server list can't be read now"
}

# ── registry_remove_server ────────────────────────────────────

@test "registry_remove_server: refuses a server with stacks, unless --unplace" {
    two_servers
    run lib 'load_config; registry_remove_server beta || echo refused; echo "${SERVER_NAMES[*]}"'
    assert_output "beta still has stacks placed on it: postgres
refused
alpha beta"
    run lib 'load_config; registry_remove_server beta --unplace
        echo "${SERVER_NAMES[*]} [${SERVER_ADDR[beta]:-}] [$(server_of_stack postgres)]"'
    assert_success
    assert_output "alpha [] []"
}

@test "registry_remove_server: unknown server" {
    two_servers
    run lib 'load_config; registry_remove_server nope'
    assert_failure
    assert_output "No server named 'nope'"
}

# ── servers.sh add ────────────────────────────────────────────

@test "servers.sh add: registers a server that answers and sends the list to all" {
    two_servers
    beta_current
    probe 10.0.0.3 'serial 0' 'mode single' 'this -' 'runtime ok podman'
    run servers add gamma 10.0.0.3 --user admin --repo /home/admin/lab --yes
    assert_success
    assert_file_contains "$(registry)" "serial 5"
    assert_file_contains "$(registry)" "server gamma 10.0.0.3 admin /home/admin/lab"
    assert_called "admin@10.0.0.3 cd /home/admin/lab && ./scripts/sync-servers.sh --receive gamma"
    assert_called "ops@10.0.0.2 cd /srv/lab && ./scripts/sync-servers.sh --receive beta"
    run cmp "$(registry)" "$REMOTES/10.0.0.3/received"
    assert_success
}

@test "servers.sh add: refuses a server that doesn't answer, unless --force" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    run servers add gamma 10.0.0.3 --yes
    assert_failure 1
    assert_output_contains "No answer from tester@10.0.0.3"
    assert_equal "$(snapshot)" "$before"

    run servers add gamma 10.0.0.3 --force --yes
    assert_success
    assert_file_contains "$(registry)" "server gamma 10.0.0.3 tester"
    assert_file_contains "$(state_file)" "REGISTRY_UNSYNCED=gamma"
}

@test "servers.sh add: refuses a machine that is another server in a list" {
    two_servers
    beta_current
    probe 10.0.0.3 'serial 3' 'mode multi' 'this delta' 'runtime ok docker'
    local before; before=$(snapshot)
    run servers add gamma 10.0.0.3 --yes
    assert_failure 1
    assert_output_contains "already server 'delta'"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh add: refuses while another server has a newer list" {
    two_servers
    remote 10.0.0.2 'serial 9' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    probe 10.0.0.3 'serial 0' 'mode single' 'this -' 'runtime ok podman'
    local before; before=$(snapshot)
    run servers add gamma 10.0.0.3 --yes
    assert_failure 1
    assert_output_contains "newer server list"
    assert_equal "$(snapshot)" "$before"
    refute_called "--receive"
}

@test "servers.sh add: refuses a name or address already listed, and bad values" {
    two_servers
    run servers add beta 10.0.0.9 --yes
    assert_failure 1
    assert_output_contains "already a server named beta"
    beta_current
    run servers add gamma 10.0.0.2 --force --yes
    assert_failure 1
    assert_output_contains "beta already has the address 10.0.0.2"
    run servers add gamma '10.0.0.3;id' --force --yes
    assert_failure 1
    refute_called "--receive"
}

@test "servers.sh add: needs a multi-server setup" {
    write_conf 'DEPLOYMENT_MODE="single"'
    run servers add gamma 10.0.0.3 --yes
    assert_failure 1
    assert_output_contains "isn't set up for multi-server"
}

# ── servers.sh remove ─────────────────────────────────────────

@test "servers.sh remove: refuses a server with stacks without a terminal or --unplace" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    run servers remove beta --yes
    assert_failure 1
    assert_output_contains "beta still has stacks placed on it: postgres"
    assert_equal "$(snapshot)" "$before"
}

@test "servers.sh remove: --unplace takes its stacks off the list and tells the others" {
    two_servers
    printf 'server gamma 10.0.0.3 ops /srv/lab\n' >> "$(registry)"
    beta_current
    remote 10.0.0.3
    cp "$(registry)" "$REMOTES/10.0.0.3/servers"
    run servers remove beta --unplace --yes
    assert_success
    assert_equal "$(grep -v '^#' "$(registry)")" "serial 5
server alpha 10.0.0.1 ops /srv/lab
server gamma 10.0.0.3 ops /srv/lab"
    assert_called "ops@10.0.0.3 cd /srv/lab && ./scripts/sync-servers.sh --receive gamma"
    refute_called "--receive beta"
}

@test "servers.sh remove: refuses this server and unknown ones" {
    two_servers
    run servers remove alpha --yes
    assert_failure 1
    assert_output_contains "alpha is this server"
    run servers remove nope --yes
    assert_failure 1
    assert_output_contains "No server named nope"
}

# ── status and probe ──────────────────────────────────────────

@test "server_probe: without a runtime, stack states are unknown" {
    two_servers
    run lib 'server_probe'
    assert_success
    assert_output "serial 4
mode multi
this alpha
runtime not-chosen -
stack postgres unknown
stack object-storage unknown
stack llm unknown
stack jupyter unknown
stack langfuse unknown
stack pipelines unknown
stack dashboard unknown
stack monitoring unknown
stack monitoring-agent unknown"
}

@test "servers.sh status: flags a stack running where it isn't placed, and an old list" {
    two_servers
    probe 10.0.0.2 'serial 3' 'mode multi' 'this beta' 'runtime ok podman' \
        'stack postgres running' 'stack dashboard not-installed' \
        'stack object-storage not-installed' 'stack llm running'
    run servers status
    assert_failure 1
    assert_output_contains "PostgreSQL + pgAdmin: running"
    assert_output_contains "LLM gateway (Ollama + LiteLLM): running here, but placed on no server"
    assert_output_contains "serial 3, older (here 4)"
}

@test "servers.sh status: reports a server that doesn't answer" {
    two_servers
    run servers status
    assert_failure 1
    assert_output_contains "No answer: SSH as ops"
}

# ── sync-servers.sh --force ───────────────────────────────────

@test "sync-servers.sh --force: settles a conflict with this server's list" {
    two_servers
    remote 10.0.0.2 'serial 6' 'server alpha 10.0.0.1 ops /srv/lab' 'server beta 10.0.0.2 ops /srv/lab'
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --force --yes < /dev/null
    assert_success
    assert_file_contains "$(registry)" "serial 7"
    assert_file_contains "$(registry)" "stack postgres beta"
    run cmp "$(registry)" "$REMOTES/10.0.0.2/received"
    assert_success
}

@test "sync-servers.sh --force: asks first" {
    two_servers
    beta_current
    local before; before=$(snapshot)
    run bash "$REPO_ROOT/scripts/sync-servers.sh" --force < /dev/null
    assert_success
    assert_output_contains "Cancelled."
    assert_equal "$(snapshot)" "$before"
}
