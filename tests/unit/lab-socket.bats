#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in stubs; bats subshells
# The scripts that delete things reach only the lab's own Docker socket, and
# only after they know that socket answers as Docker.
#
# The `docker` stub here records which endpoint every call would reach, in the
# real CLI's order: DOCKER_HOST, then DOCKER_CONTEXT, then the current context
# (config.json), then the default socket. A call to "prod" (a remote engine the
# user has pointed their shell or their context at) is never acceptable.
#
# Rootful Docker's socket is a hardcoded path that can't be faked, so the
# rootful runs put a shell function `[` in BASH_ENV that answers the tests of
# /var/run/docker.sock: present, and writable (or not, for the `sudo docker`
# path). That reaches scripts run whole.
# cspell:words getent ignor

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
    unset DOCKER_CONTEXT STUB_DAEMON STUB_VERSION_FAILS STUB_VERSION_EMPTY STUB_PODMAN STUB_REMOVE_FAILS
    unset DOCKER_TLS DOCKER_TLS_VERIFY DOCKER_CERT_PATH
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    mkdir -p "$XDG_RUNTIME_DIR"
    export ENDPOINT_LOG="$BATS_TEST_TMPDIR/endpoints.log"
    export TLS_LOG="$BATS_TEST_TMPDIR/tls.log"
    export WORLD_DIR="$BATS_TEST_TMPDIR/world"
    : > "$ENDPOINT_LOG"
    : > "$TLS_LOG"
}

# ── Fixtures ──────────────────────────────────────────────────

# The lab's own socket for a mode.
lab_endpoint_of() {
    if [ "$1" = rootless ]; then
        echo "unix://$XDG_RUNTIME_DIR/docker.sock"
    else
        echo "unix:///var/run/docker.sock"
    fi
}

# Answer the tests of the rootful socket's path: `open` is a socket the user
# can write to, `sudo` one only root can.
rootful_socket() {
    export DOCKER_SOCK_ACCESS="$1"
    cat > "$BATS_TEST_TMPDIR/socket-shim.sh" << 'SHIM'
[() {
    local -a a=()
    local i
    for ((i = 1; i <= $#; i++)); do
        if [[ ${!i} == /var/run/docker.sock && ${#a[@]} -gt 0 ]]; then
            case "${a[-1]}" in
                -S | -e | -r) a[-1]=-n; a+=(x); continue ;;
                -w)
                    if [[ ${DOCKER_SOCK_ACCESS:-} == open ]]; then a[-1]=-n; else a[-1]=-z; fi
                    a+=(x); continue ;;
            esac
        fi
        a+=("${!i}")
    done
    builtin [ "${a[@]}"
}
SHIM
    export BASH_ENV="$BATS_TEST_TMPDIR/socket-shim.sh"
}

# sudo as it is on a host with env_reset: DOCKER_HOST and DOCKER_CONTEXT don't
# get through (unless -E), root has its own home, and `VAR=value` before the
# command is passed on. Only docker is run; everything else is only logged.
sudo_for_docker() {
    stub sudo 'keep=false
while [ $# -gt 0 ]; do
    case "$1" in
        -n) shift ;;
        -E) keep=true; shift ;;
        [A-Za-z_]*=*) pending+=("$1"); shift ;;
        *) break ;;
    esac
done
if [ "$keep" = false ]; then
    unset DOCKER_HOST DOCKER_CONTEXT DOCKER_TLS DOCKER_TLS_VERIFY DOCKER_CERT_PATH
    export HOME="$BATS_TEST_TMPDIR/root-home"
fi
for kv in "${pending[@]}"; do export "${kv?}"; done
if [ "${1:-}" = env ]; then shift; while [[ "${1:-}" == [A-Za-z_]*=* ]]; do export "$1"; shift; done; fi
[ "${1:-}" = docker ] || exit 0
"$@"'
}

# The `docker` every test talks to: the fake world behind a front that records
# the endpoint of each call, answers `version` as Docker (or Podman, or not at
# all), and fails everything when the daemon is down.
#   STUB_PODMAN=1          the engine answers as Podman ("Podman Engine")
#   STUB_PODMAN=with-engine  as Podman, with a component named "Engine" too
#   STUB_VERSION_FAILS=1   `docker version` exits 1, other queries answer
#   STUB_VERSION_EMPTY=1   `docker version` exits 0 and prints nothing
#   STUB_REMOVE_FAILS=1    every removal fails (what it names stays)
#   STUB_DAEMON=down       every query fails
endpoint_front() {
    mv "$STUB_BIN/docker" "$STUB_BIN/wrapped-docker"
    cat > "$STUB_BIN/docker" << 'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = --version ]; then echo 'Docker version 29.1.2, build abc1234'; exit 0; fi
# `docker context show` only reads the local config: it reaches no engine.
if [ "${1:-}" = context ] && [ "${2:-}" = show ]; then
    if [ -n "${DOCKER_HOST:-}" ]; then echo default; exit 0; fi
    ctx="${DOCKER_CONTEXT:-}"
    if [ -z "$ctx" ] && [ -f "$HOME/.docker/config.json" ]; then
        ctx=$(sed -n 's/.*"currentContext": *"\([^"]*\)".*/\1/p' "$HOME/.docker/config.json")
    fi
    echo "${ctx:-default}"
    exit 0
fi
# -H beats everything else, as in the real CLI, and isn't part of the command.
host_flag=""
if [ "${1:-}" = -H ]; then host_flag="$2"; shift 2; fi
if [ -n "$host_flag" ]; then
    ep="$host_flag"
elif [ -n "${DOCKER_HOST:-}" ]; then
    ep="$DOCKER_HOST"
else
    ctx="${DOCKER_CONTEXT:-}"
    if [ -z "$ctx" ] && [ -f "$HOME/.docker/config.json" ]; then
        ctx=$(sed -n 's/.*"currentContext": *"\([^"]*\)".*/\1/p' "$HOME/.docker/config.json")
    fi
    case "$ctx" in
        "" | default) ep=unix:///var/run/docker.sock ;;
        *) ep=$(cat "$HOME/.docker/contexts/$ctx" 2> /dev/null) || ep="unknown-context:$ctx" ;;
    esac
fi
printf '%s endpoint=%s\n' "$*" "$ep" >> "$ENDPOINT_LOG"
# A call that carries TLS settings from the user's shell to the lab's socket.
if [ -n "${DOCKER_TLS:-}${DOCKER_TLS_VERIFY:-}${DOCKER_CERT_PATH:-}" ]; then
    printf '%s tls=%s/%s/%s\n' "$*" "${DOCKER_TLS:-}" "${DOCKER_TLS_VERIFY:-}" "${DOCKER_CERT_PATH:-}" >> "$TLS_LOG"
fi
if [ "${STUB_DAEMON:-up}" = down ]; then
    echo "Cannot connect to the Docker daemon" >&2
    exit 1
fi
if [ "${1:-}" = version ]; then
    source "$REPO_ROOT/tests/fixtures/engine-version.sh"
    shift
    engine_version_answer "$@"
    exit
fi
# Removals that don't work, whatever is asked: what they name is left.
if [ -n "${STUB_REMOVE_FAILS:-}" ]; then
    case "${1:-} ${2:-}" in
        "rm "* | "rmi "* | "volume rm" | "network rm" | "container rm" | "image rm")
            printf '%s\n' "docker $*" >> "$STUB_LOG"
            echo "Error: cannot remove" >&2
            exit 1 ;;
    esac
fi
if [ "${1:-} ${2:-} ${3:-}" = "container inspect -f" ]; then
    printf '%s\n' "docker $*" >> "$STUB_LOG"
    [ -f "$WORLD_DIR/container/$5" ] && echo running
    exit
fi
# What an installer waits for: a container that is healthy.
if [ "${1:-}" = inspect ] && [[ "$*" == *Health* ]]; then
    echo healthy
    exit 0
fi
if [ "$*" = "ps -aq" ]; then
    printf '%s\n' "docker $*" >> "$STUB_LOG"
    cat "$WORLD_DIR/every-container" 2> /dev/null
    exit 0
fi
exec "$STUB_BIN/wrapped-docker" "$@"
STUB
    chmod +x "$STUB_BIN/docker"
}

# The lab's stacks as the scripts find them: postgres installed (its compose
# project and what it created) plus a removed stack's leftovers.
lab_state() {
    deploy_compose
    fake_world docker
    exists container ailab-postgres
    exists volume ailab-postgres-data
    exists network ailab-postgres
    mkdir -p "$(compose_dir)/mongodb"
    touch "$(compose_dir)/mongodb/compose.yaml"
    in_project mongodb containers mongodb
    in_project mongodb volumes mongodb-data
    exists container mongodb
    exists volume mongodb-data
    endpoint_front
}

# A server with a stack installed. Docker is rootless, with a socket, or
# rootful, with the socket's path faked.
lab_server() {  # rootless|rootful [open|sudo]
    use_runtime docker "$1"
    stub systemctl
    stub ufw
    write_env 'POSTGRES_PASSWORD=secret'
    if [ "$1" = rootless ]; then
        fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    else
        rootful_socket "${2:-open}"
    fi
    lab_state
}

# A host with Docker and containers, but no stack: what uninstall-runtime.sh
# acts on (it is blocked while stacks are installed).
uninstall_server() {  # rootless|rootful
    stub sudo
    stub systemctl 'exit 1'
    stub apt-get
    stub dpkg-query 'exit 1'
    stub getent
    fake_world docker
    echo abc123 > "$WORLD_DIR/every-container"
    endpoint_front
    if [ "$1" = rootless ]; then fake_socket "$XDG_RUNTIME_DIR/docker.sock"; fi
}

# What a user's shell or Docker config can do to the CLI.
OTHER_ENDPOINTS=(host_ssh host_tcp context_env context_current own_host_current_context)

IGNORED=""
# scenario <name> <the lab's socket> — the environment for one case.
scenario() {
    unset DOCKER_HOST DOCKER_CONTEXT
    # TLS settings of the user's own remote engine, set in every scenario.
    export DOCKER_TLS=1 DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$BATS_TEST_TMPDIR/prod-certs"
    mkdir -p "$HOME/.docker/contexts"
    printf '%s' ssh://prod > "$HOME/.docker/contexts/prod"
    printf '%s\n' '{}' > "$HOME/.docker/config.json"
    IGNORED=""
    case "$1" in
        host_ssh) export DOCKER_HOST=ssh://prod; IGNORED=ssh://prod ;;
        host_tcp) export DOCKER_HOST=tcp://prod:2375; IGNORED=tcp://prod:2375 ;;
        context_env) export DOCKER_CONTEXT=prod; IGNORED=prod ;;
        context_current)
            printf '%s\n' '{"currentContext": "prod"}' > "$HOME/.docker/config.json"
            IGNORED=prod ;;
        # DOCKER_HOST is the lab's own socket, but the context behind it is prod.
        own_host_current_context)
            export DOCKER_HOST="$2"
            printf '%s\n' '{"currentContext": "prod"}' > "$HOME/.docker/config.json" ;;
        *) _fail "unknown scenario $1" ;;
    esac
}

# Calls that delete or change something, as the endpoint log has them.
DELETING='^(rm |rmi |container rm|volume rm|network rm|image rm|system prune|compose )'

# assert_only_lab_socket <label> <the lab's socket> — every call went there.
assert_only_lab_socket() {
    local bad
    [ ! -s "$TLS_LOG" ] || _fail "$1: calls to the lab's socket carried TLS settings:" "$(cat "$TLS_LOG")"
    bad=$(awk -v want=" endpoint=$2" '{ n = length($0); if (substr($0, n - length(want) + 1) != want) print }' "$ENDPOINT_LOG")
    [ -z "$bad" ] || _fail "$1: calls left the lab's socket ($2):" "$bad"
}

assert_no_deleting_call() {
    ! grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "$1: something was deleted" "$(cat "$ENDPOINT_LOG")"
}

# The ways a destructive script can be pointed at a remote engine, one after
# the other. Each runs on a fresh world and must delete on the lab's socket only.
#   confined <mode> <expected status> <command...>
confined() {
    local mode="$1" want_status="$2" sc ep proof="${PROOF:-$DELETING}"
    shift 2
    ep=$(lab_endpoint_of "$mode")
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$STUB_LOG"
        if [ "$FRESH" = lab ]; then lab_state; else uninstall_world_again; fi
        run "$@"
        [ "$want_status" = any ] || [ "$status" -eq "$want_status" ] || _fail "$sc: expected status $want_status, got $status" "output: $output"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE "$proof" "$ENDPOINT_LOG" || _fail "$sc: the run did nothing to prove anything" "output: $output"
        # A rootless Docker's own DOCKER_HOST beats the current context before
        # anything could read it, so there only the others are worth naming.
        if [ -n "$IGNORED" ] && { [ "$sc" != context_current ] || [ "$mode" = rootful ]; }; then
            [[ "$output" == *"$IGNORED"* ]] || _fail "$sc: the output doesn't name $IGNORED" "output: $output"
        fi
    done
}
FRESH=lab
uninstall_world_again() {
    fake_world docker
    echo abc123 > "$WORLD_DIR/every-container"
    endpoint_front
}

# script <input> <name> [args...] — run scripts/<name> with that on stdin.
script() { timeout 120 bash "$REPO_ROOT/scripts/$2" "${@:3}" <<< "$1"; }

# ── 1. Only the lab's own socket ──────────────────────────────

@test "uninstall-runtime.sh: rootless Docker only reaches its own socket whatever the environment says" {
    uninstall_server rootless
    FRESH=uninstall confined rootless any script "" uninstall-runtime.sh --yes
}

@test "uninstall-runtime.sh: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    uninstall_server rootful
    FRESH=uninstall confined rootful any script "" uninstall-runtime.sh --yes
}

@test "reset.sh: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    confined rootless 0 script "" reset.sh --yes
}

@test "reset.sh: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    confined rootful 0 script "" reset.sh --yes
}

@test "reset.sh --full: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    confined rootless 0 script "" reset.sh --yes --full
}

@test "reset.sh --full: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    confined rootful 0 script "" reset.sh --yes --full
}

@test "reset.sh --leftovers: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    confined rootless 0 script "" reset.sh --yes --leftovers
}

@test "reset.sh --leftovers: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    confined rootful 0 script "" reset.sh --yes --leftovers
}

@test "destroy.sh: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    confined rootless 0 script $'1\ny' destroy.sh
}

@test "destroy.sh: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    confined rootful 0 script $'1\ny' destroy.sh
}

@test "start-fresh.sh --delete-data: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    confined rootless any script "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "start-fresh.sh --delete-data: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    confined rootful any script "" start-fresh.sh --yes --delete-data --skip-backup
}

# What other servers run over SSH: its container queries must stay on the lab's socket too.
@test "servers.sh --probe: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    PROOF='^container inspect' confined rootless 0 script "" servers.sh --probe
}

@test "servers.sh --probe: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    PROOF='^container inspect' confined rootful 0 script "" servers.sh --probe
}

# ── 2. An engine on the lab's socket that answers as Podman ──

# Nothing was asked to be removed, and nothing was.
refuses_podman() {  # <mode> <input> <script> [args...]
    local mode="$1" input="$2"
    shift 2
    export STUB_PODMAN="${PODMAN_KIND:-1}"
    run script "$input" "$@"
    assert_failure 1
    assert_output_contains "Podman"
    assert_no_deleting_call "podman engine"
    assert_only_lab_socket "podman engine" "$(lab_endpoint_of "$mode")"
    assert_equal "$(grep -cE '^(rm|rmi|stop|--force|prune|delete)( |$)' "$STUB_LOG" || true)" 0
}

@test "destroy.sh: rootless Docker whose engine answers as Podman is refused, nothing is removed" {
    lab_server rootless
    refuses_podman rootless $'1\ny' destroy.sh
}

@test "destroy.sh: rootful Docker whose engine answers as Podman is refused, nothing is removed" {
    lab_server rootful
    refuses_podman rootful $'1\ny' destroy.sh
}

@test "destroy.sh: destroying all is refused too when the engine answers as Podman" {
    local all
    lab_server rootless
    all=$(($(lib 'echo ${#STACK_ORDER[@]}') + 1))
    refuses_podman rootless "$all"$'\ny\nYES' destroy.sh
}

@test "start-fresh.sh --delete-data: rootless Docker whose engine answers as Podman is refused, nothing is removed" {
    lab_server rootless
    refuses_podman rootless "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "start-fresh.sh --delete-data: rootful Docker whose engine answers as Podman is refused, nothing is removed" {
    lab_server rootful
    refuses_podman rootful "" start-fresh.sh --yes --delete-data --skip-backup
}

# ── 3. `docker version` fails but `docker ps` answers ─────────

# The Podman check can't be made, so nothing may be deleted.
refuses_unverified() {  # <mode> <input> <script> [args...]
    local mode="$1" input="$2"
    shift 2
    export STUB_VERSION_FAILS=1
    run script "$input" "$@"
    assert_failure 1
    assert_output_contains "doesn't confirm it is Docker"
    assert_no_deleting_call "version fails"
    assert_only_lab_socket "version fails" "$(lab_endpoint_of "$mode")"
    assert_equal "$(grep -cE '^(rm|rmi|stop|--force|prune|delete)( |$)' "$STUB_LOG" || true)" 0
}

@test "reset.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootless)" {
    lab_server rootless
    refuses_unverified rootless "" reset.sh --yes
}

@test "reset.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootful)" {
    lab_server rootful
    refuses_unverified rootful "" reset.sh --yes
}

@test "reset.sh --full: deletes nothing and exits 1 when docker version fails but docker ps answers (rootless)" {
    lab_server rootless
    refuses_unverified rootless "" reset.sh --yes --full
}

@test "reset.sh --full: deletes nothing and exits 1 when docker version fails but docker ps answers (rootful)" {
    lab_server rootful
    refuses_unverified rootful "" reset.sh --yes --full
}

@test "destroy.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootless)" {
    lab_server rootless
    refuses_unverified rootless $'1\ny' destroy.sh
}

@test "destroy.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootful)" {
    lab_server rootful
    refuses_unverified rootful $'1\ny' destroy.sh
}

@test "start-fresh.sh --delete-data: deletes nothing and exits 1 when docker version fails but docker ps answers (rootless)" {
    lab_server rootless
    refuses_unverified rootless "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "start-fresh.sh --delete-data: deletes nothing and exits 1 when docker version fails but docker ps answers (rootful)" {
    lab_server rootful
    refuses_unverified rootful "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "uninstall-runtime.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootless)" {
    uninstall_server rootless
    refuses_unverified rootless "" uninstall-runtime.sh --yes
}

@test "uninstall-runtime.sh: deletes nothing and exits 1 when docker version fails but docker ps answers (rootful)" {
    uninstall_server rootful
    refuses_unverified rootful "" uninstall-runtime.sh --yes
}

@test "uninstall-runtime.sh: with the daemon really stopped it still runs and skips the prune (rootless)" {
    uninstall_server rootless
    export STUB_DAEMON=down
    run script "" uninstall-runtime.sh --yes
    assert_output_contains "not reachable"
    assert_no_deleting_call "daemon down"
    refute_output_contains "talks to Podman"
    # It went on: the later steps ran.
    assert_output_contains "Verification"
}

@test "uninstall-runtime.sh: with the daemon really stopped it still runs and skips the prune (rootful)" {
    uninstall_server rootful
    export STUB_DAEMON=down
    run script "" uninstall-runtime.sh --yes
    assert_output_contains "not reachable"
    assert_no_deleting_call "daemon down"
    refute_output_contains "talks to Podman"
    assert_output_contains "Verification"
}

# ── 6. The sudo docker path ───────────────────────────────────

# Rootful Docker, a user without access to the socket: every docker command goes
# through sudo, which drops the user's DOCKER_HOST and DOCKER_CONTEXT. Deleting
# still works, and on the lab's socket.
sudo_server() {
    lab_server rootful sudo
    sudo_for_docker
}

@test "reset.sh: through sudo docker it still deletes, on the lab's socket" {
    local sc
    sudo_server
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" unix:///var/run/docker.sock
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$STUB_LOG"
        lab_state
        run script "" reset.sh --yes
        assert_success
        assert_only_lab_socket "$sc" unix:///var/run/docker.sock
        grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "$sc: nothing was deleted" "output: $output"
        assert_called "sudo docker -H unix:///var/run/docker.sock rm -f ailab-postgres"
    done
}

@test "destroy.sh: through sudo docker it still deletes, on the lab's socket" {
    local sc
    sudo_server
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" unix:///var/run/docker.sock
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$STUB_LOG"
        lab_state
        run script $'1\ny' destroy.sh
        assert_success
        assert_only_lab_socket "$sc" unix:///var/run/docker.sock
        grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "$sc: nothing was deleted" "output: $output"
        assert_called "sudo docker -H unix:///var/run/docker.sock rm -f ailab-postgres"
    done
}

@test "uninstall-runtime.sh: through sudo docker it still removes the containers and prunes, on the lab's socket" {
    local sc
    uninstall_server rootful
    rootful_socket sudo
    sudo_for_docker
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" unix:///var/run/docker.sock
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$STUB_LOG"
        uninstall_world_again
        run script "" uninstall-runtime.sh --yes
        assert_only_lab_socket "$sc" unix:///var/run/docker.sock
        grep -qE '^system prune' "$ENDPOINT_LOG" || _fail "$sc: no prune" "output: $output"
        assert_called "sudo docker -H unix:///var/run/docker.sock rm -f abc123"
        assert_called "sudo docker -H unix:///var/run/docker.sock system prune -a -f --volumes"
    done
}

# ── 7. --verify asks nothing of sudo ──────────────────────────

@test "uninstall-runtime.sh --verify: makes no docker version query through sudo" {
    uninstall_server rootful
    rootful_socket sudo
    stub sudo
    run script "" uninstall-runtime.sh --verify
    refute_called "sudo docker version"
    refute_called "sudo docker rm"
    refute_called "sudo docker system"
}

# ── 8. The engine's identity: Podman by either spelling, and an empty answer ──

@test "reset.sh: an engine whose components are Podman Engine and Engine is still Podman (rootless)" {
    lab_server rootless
    PODMAN_KIND=with-engine refuses_podman rootless "" reset.sh --yes
}

@test "reset.sh: an engine whose components are Podman Engine and Engine is still Podman (rootful)" {
    lab_server rootful
    PODMAN_KIND=with-engine refuses_podman rootful "" reset.sh --yes
}

@test "destroy.sh: an engine whose components are Podman Engine and Engine is still Podman" {
    lab_server rootless
    PODMAN_KIND=with-engine refuses_podman rootless $'1\ny' destroy.sh
}

@test "start-fresh.sh --delete-data: an engine whose components are Podman Engine and Engine is still Podman" {
    lab_server rootless
    PODMAN_KIND=with-engine refuses_podman rootless "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "uninstall-runtime.sh: an engine whose components are Podman Engine and Engine removes nothing" {
    uninstall_server rootless
    export STUB_PODMAN=with-engine
    run script "" uninstall-runtime.sh --yes
    assert_no_deleting_call "podman engine"
    assert_output_contains "Podman"
}

# An empty answer with exit status 0 isn't Docker's: nothing may be deleted.
refuses_empty_version() {  # <mode> <input> <script> [args...]
    local mode="$1" input="$2"
    shift 2
    export STUB_VERSION_EMPTY=1
    run script "$input" "$@"
    assert_failure 1
    assert_no_deleting_call "empty version"
    assert_only_lab_socket "empty version" "$(lab_endpoint_of "$mode")"
    assert_equal "$(grep -cE '^(rm|rmi|stop|--force|prune|delete)( |$)' "$STUB_LOG" || true)" 0
}

@test "reset.sh: deletes nothing and exits 1 when docker version answers with nothing (rootless)" {
    lab_server rootless
    refuses_empty_version rootless "" reset.sh --yes
}

@test "reset.sh: deletes nothing and exits 1 when docker version answers with nothing (rootful)" {
    lab_server rootful
    refuses_empty_version rootful "" reset.sh --yes
}

@test "reset.sh --full: deletes nothing and exits 1 when docker version answers with nothing" {
    lab_server rootless
    refuses_empty_version rootless "" reset.sh --yes --full
}

@test "destroy.sh: deletes nothing and exits 1 when docker version answers with nothing (rootless)" {
    lab_server rootless
    refuses_empty_version rootless $'1\ny' destroy.sh
}

@test "destroy.sh: deletes nothing and exits 1 when docker version answers with nothing (rootful)" {
    lab_server rootful
    refuses_empty_version rootful $'1\ny' destroy.sh
}

@test "start-fresh.sh --delete-data: deletes nothing and exits 1 when docker version answers with nothing" {
    lab_server rootless
    refuses_empty_version rootless "" start-fresh.sh --yes --delete-data --skip-backup
}

@test "uninstall-runtime.sh: deletes nothing and exits 1 when docker version answers with nothing" {
    uninstall_server rootless
    refuses_empty_version rootless "" uninstall-runtime.sh --yes
}

@test "a real Docker's answer (Engine, containerd, runc, docker-init) is accepted: reset.sh deletes" {
    lab_server rootless
    run script "" reset.sh --yes
    assert_success
    assert_called "docker rm -f ailab-postgres"
}

# ── 9. TLS settings never reach the lab's socket ──────────────

@test "reset.sh: DOCKER_TLS, DOCKER_TLS_VERIFY and DOCKER_CERT_PATH are not passed to the lab's socket" {
    lab_server rootless
    export DOCKER_TLS=1 DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$BATS_TEST_TMPDIR/prod-certs"
    run script "" reset.sh --yes
    assert_success
    grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "nothing was deleted" "output: $output"
    assert_only_lab_socket tls "$(lab_endpoint_of rootless)"
}

@test "destroy.sh: the TLS settings are not passed to the lab's socket (rootful)" {
    lab_server rootful
    export DOCKER_TLS=1 DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$BATS_TEST_TMPDIR/prod-certs"
    run script $'1\ny' destroy.sh
    assert_success
    grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "nothing was deleted" "output: $output"
    assert_only_lab_socket tls "$(lab_endpoint_of rootful)"
}

@test "uninstall-runtime.sh: the TLS settings are not passed to the lab's socket" {
    uninstall_server rootless
    export DOCKER_TLS=1 DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$BATS_TEST_TMPDIR/prod-certs"
    run script "" uninstall-runtime.sh --yes
    grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "nothing was deleted" "output: $output"
    assert_only_lab_socket tls "$(lab_endpoint_of rootless)"
}

@test "TLS settings with the lab's own DOCKER_HOST set: still none reach the socket" {
    lab_server rootless
    DOCKER_HOST=$(lab_endpoint_of rootless)
    export DOCKER_HOST DOCKER_TLS_VERIFY=1 DOCKER_CERT_PATH="$BATS_TEST_TMPDIR/prod-certs"
    run script "" reset.sh --yes
    assert_success
    assert_only_lab_socket tls "$(lab_endpoint_of rootless)"
}

# ── 10. Rootless with DOCKER_HOST already the rootless socket ──

# Nothing is being ignored, so nothing is said about ignoring.
refute_ignore_message() {
    [[ "${output,,}" != *ignor* ]] || _fail "the output talks about ignoring something" "output: $output"
}

@test "reset.sh: rootless with DOCKER_HOST set to its own socket says nothing about ignoring it" {
    lab_server rootless
    DOCKER_HOST=$(lab_endpoint_of rootless)
    export DOCKER_HOST
    run script "" reset.sh --yes
    assert_success
    refute_ignore_message
    assert_only_lab_socket own "$(lab_endpoint_of rootless)"
}

@test "destroy.sh: rootless with DOCKER_HOST set to its own socket says nothing about ignoring it" {
    lab_server rootless
    DOCKER_HOST=$(lab_endpoint_of rootless)
    export DOCKER_HOST
    run script $'1\ny' destroy.sh
    assert_success
    refute_ignore_message
}

@test "start-fresh.sh: rootless with DOCKER_HOST set to its own socket says nothing about ignoring it" {
    lab_server rootless
    DOCKER_HOST=$(lab_endpoint_of rootless)
    export DOCKER_HOST
    run script "" start-fresh.sh --yes --delete-data --skip-backup
    refute_ignore_message
}

@test "uninstall-runtime.sh: rootless with DOCKER_HOST set to its own socket says nothing about ignoring it" {
    uninstall_server rootless
    DOCKER_HOST=$(lab_endpoint_of rootless)
    export DOCKER_HOST
    run script "" uninstall-runtime.sh --yes
    refute_ignore_message
}

@test "a foreign DOCKER_HOST is still reported as ignored" {
    lab_server rootless
    export DOCKER_HOST=ssh://prod
    run script "" reset.sh --yes
    assert_success
    [[ "${output,,}" == *ignor* ]] || _fail "no message about the ignored DOCKER_HOST" "output: $output"
    assert_output_contains "ssh://prod"
}

# Docker's own rootless context is the same endpoint as the lab's socket, so it
# is neutralized but not reported as something ignored.
rootless_context_case() {  # env|current|foreign
    local ep
    ep=$(lab_endpoint_of rootless)
    lab_server rootless
    mkdir -p "$HOME/.docker/contexts"
    printf '%s' "$ep" > "$HOME/.docker/contexts/rootless"
    printf '%s' ssh://prod > "$HOME/.docker/contexts/prod"
    printf '%s\n' '{}' > "$HOME/.docker/config.json"
    case "$1" in
        env) export DOCKER_CONTEXT=rootless ;;
        current) printf '%s\n' '{"currentContext": "rootless"}' > "$HOME/.docker/config.json" ;;
        foreign) export DOCKER_CONTEXT=prod ;;
    esac
    : > "$ENDPOINT_LOG"
    run script "" reset.sh --yes
    assert_success
    assert_only_lab_socket "rootless context $1" "$ep"
}

@test "reset.sh: rootless with DOCKER_CONTEXT=rootless says nothing about ignoring it" {
    rootless_context_case env
    refute_ignore_message
    [[ "$output" != *"docker context rootless"* ]] || _fail "the rootless context was reported" "output: $output"
}

@test "reset.sh: rootless with the current context rootless says nothing about ignoring it" {
    rootless_context_case current
    refute_ignore_message
    [[ "$output" != *"docker context rootless"* ]] || _fail "the rootless context was reported" "output: $output"
}

@test "reset.sh: rootless with DOCKER_CONTEXT=prod still reports it as ignored" {
    rootless_context_case foreign
    [[ "${output,,}" == *ignor* ]] || _fail "no message about the ignored context" "output: $output"
    assert_output_contains "docker context prod"
}

@test "reset.sh: rootful with DOCKER_CONTEXT=rootless still reports it as ignored" {
    lab_server rootful
    mkdir -p "$HOME/.docker/contexts"
    printf '%s' ssh://prod > "$HOME/.docker/contexts/rootless"
    printf '%s\n' '{}' > "$HOME/.docker/config.json"
    export DOCKER_CONTEXT=rootless
    run script "" reset.sh --yes
    assert_success
    assert_output_contains "docker context rootless"
    assert_only_lab_socket "rootful rootless context" "$(lab_endpoint_of rootful)"
}

# ── 11. restore.sh ────────────────────────────────────────────

# A backup folder holding the PostgreSQL volume, as backup.sh writes it.
restore_backup() {
    local src="$BATS_TEST_TMPDIR/vol-src" dest="$BATS_TEST_TMPDIR/drive/ai-engineering-lab/20261101-100000"
    mkdir -p "$src" "$dest"
    echo data > "$src/file"
    tar czf "$dest/ailab-postgres-data.tar.gz" -C "$src" .
    echo "$dest"
}

restore_run() { script "" restore.sh --from "$(restore_backup)" --all --yes; }

@test "restore.sh: rootless Docker only reaches its own socket whatever the environment says" {
    lab_server rootless
    PROOF='^(stop |run --rm -v ailab-postgres-data:/data)' confined rootless 0 restore_run
}

@test "restore.sh: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    lab_server rootful
    PROOF='^(stop |run --rm -v ailab-postgres-data:/data)' confined rootful 0 restore_run
}

@test "restore.sh: through sudo docker it still restores, on the lab's socket" {
    local sc
    lab_server rootful sudo
    sudo_for_docker
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" unix:///var/run/docker.sock
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$STUB_LOG"
        lab_state
        run restore_run
        assert_success
        assert_only_lab_socket "$sc" unix:///var/run/docker.sock
        assert_called "sudo docker -H unix:///var/run/docker.sock stop ailab-postgres"
    done
}

# Nothing was stopped, started, created or loaded.
assert_nothing_restored() {
    ! grep -qE '^(stop|start|run|volume create|rm|rmi|compose) ' "$ENDPOINT_LOG" \
        || _fail "$1: something was changed" "$(cat "$ENDPOINT_LOG")"
    assert_equal "$(grep -cE '^(stop|start|rm|rmi) ' "$STUB_LOG" || true)" 0
}

@test "restore.sh: an engine that answers as Podman is refused with exit 1, nothing is stopped or overwritten (rootless)" {
    lab_server rootless
    export STUB_PODMAN=1
    run restore_run
    assert_failure 1
    assert_output_contains "Podman"
    assert_nothing_restored podman
    assert_only_lab_socket podman "$(lab_endpoint_of rootless)"
}

@test "restore.sh: an engine that answers as Podman is refused with exit 1, nothing is stopped or overwritten (rootful)" {
    lab_server rootful
    export STUB_PODMAN=1
    run restore_run
    assert_failure 1
    assert_output_contains "Podman"
    assert_nothing_restored podman
    assert_only_lab_socket podman "$(lab_endpoint_of rootful)"
}

@test "restore.sh: Podman Engine plus Engine is refused too" {
    lab_server rootless
    export STUB_PODMAN=with-engine
    run restore_run
    assert_failure 1
    assert_nothing_restored podman
}

@test "restore.sh: an empty docker version answer is refused, nothing is stopped or overwritten" {
    lab_server rootless
    export STUB_VERSION_EMPTY=1
    run restore_run
    assert_failure 1
    assert_nothing_restored empty
}

@test "restore.sh: a docker version that fails is refused, nothing is stopped or overwritten" {
    lab_server rootless
    export STUB_VERSION_FAILS=1
    run restore_run
    assert_failure 1
    assert_nothing_restored fails
}

@test "restore.sh: on a foreign engine whose lab socket is Podman nothing reaches the foreign one either" {
    lab_server rootless
    scenario host_ssh "$(lab_endpoint_of rootless)"
    export STUB_PODMAN=1
    run restore_run
    assert_failure 1
    assert_nothing_restored podman
    assert_only_lab_socket podman "$(lab_endpoint_of rootless)"
}

# The settings archive restore.sh --state reads: the four fixed files.
state_backup() {
    local src="$BATS_TEST_TMPDIR/state-src" dest="$BATS_TEST_TMPDIR/drive/ai-engineering-lab/20261101-100000"
    mkdir -p "$src/state" "$dest"
    echo 'POSTGRES_PASSWORD=restored' > "$src/state/env"
    tar czf "$dest/state.tar.gz" -C "$src" state
    echo "$dest"
}

@test "restore.sh --state: works with no Docker installed, and says nothing about Docker or Podman" {
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootless"'
    export DOCKER_HOST=ssh://prod
    run script "" restore.sh --state --from "$(state_backup)" --yes
    assert_success
    assert_output_contains "Settings restored"
    assert_file_contains "$(env_file)" "POSTGRES_PASSWORD=restored"
    refute_output_contains "Podman"
}

@test "restore.sh --state: works with the daemon down and a foreign DOCKER_HOST" {
    lab_server rootless
    export STUB_DAEMON=down DOCKER_HOST=ssh://prod
    run script "" restore.sh --state --from "$(state_backup)" --yes
    assert_success
    assert_output_contains "Settings restored"
    assert_file_contains "$(env_file)" "POSTGRES_PASSWORD=restored"
}

@test "restore.sh --state: works when the engine answers as Podman, and touches no volume" {
    lab_server rootless
    export STUB_PODMAN=1
    run script "" restore.sh --state --from "$(state_backup)" --yes
    assert_success
    assert_file_contains "$(env_file)" "POSTGRES_PASSWORD=restored"
    assert_nothing_restored state
}

# ── 12. backup.sh ─────────────────────────────────────────────

backup_env() {
    export BACKUP_DEST="$BATS_TEST_TMPDIR/drive" BACKUP_STATE=no BACKUP_PG_DUMP=no
    mkdir -p "$BACKUP_DEST"
}

# One run with a timestamp of its own, so repeated runs don't meet an old folder.
backup_run() {
    local n
    n=$(cat "$BATS_TEST_TMPDIR/backup-n" 2> /dev/null || echo 0)
    n=$((n + 1))
    echo "$n" > "$BATS_TEST_TMPDIR/backup-n"
    TIMESTAMP="20261127-12$(printf '%04d' "$n")" script "" backup.sh "$@"
}

@test "backup.sh --all: rootless Docker only reaches its own socket whatever the environment says" {
    backup_env
    lab_server rootless
    PROOF='^run --rm -v ailab-postgres-data:/data:ro' confined rootless 0 backup_run --all
}

@test "backup.sh --all: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    backup_env
    lab_server rootful
    PROOF='^run --rm -v ailab-postgres-data:/data:ro' confined rootful 0 backup_run --all
}

@test "backup.sh --scheduled: rootless Docker only reaches its own socket whatever the environment says" {
    backup_env
    lab_server rootless
    PROOF='^run --rm -v ailab-postgres-data:/data:ro' confined rootless 0 backup_run --scheduled
}

@test "backup.sh --scheduled: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    backup_env
    lab_server rootful
    PROOF='^run --rm -v ailab-postgres-data:/data:ro' confined rootful 0 backup_run --scheduled
}

@test "backup.sh: through sudo docker it still reads the volumes, on the lab's socket" {
    local sc
    backup_env
    lab_server rootful sudo
    sudo_for_docker
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" unix:///var/run/docker.sock
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        lab_state
        run backup_run --all
        assert_success
        assert_only_lab_socket "$sc" unix:///var/run/docker.sock
        grep -q '^run --rm -v ailab-postgres-data:/data:ro' "$ENDPOINT_LOG" || _fail "$sc: no volume was read" "output: $output"
    done
}

# Refused: no volume read, nothing saved.
refuses_backup() {  # <mode> <script args...>
    local mode="$1"
    shift
    run backup_run "$@"
    assert_failure 1
    ! grep -qE '^run ' "$ENDPOINT_LOG" || _fail "a volume was read" "$(cat "$ENDPOINT_LOG")"
    assert_only_lab_socket refused "$(lab_endpoint_of "$mode")"
    [ -z "$(find "$BACKUP_DEST/ai-engineering-lab" -mindepth 1 -maxdepth 1 -type d ! -name '.*' 2> /dev/null)" ] \
        || _fail "a backup was saved" "$(ls -A "$BACKUP_DEST/ai-engineering-lab")"
}

@test "backup.sh: an engine that answers as Podman is refused (rootless)" {
    backup_env
    lab_server rootless
    export STUB_PODMAN=1
    refuses_backup rootless --all
    assert_output_contains "Podman"
}

@test "backup.sh: an engine that answers as Podman is refused (rootful)" {
    backup_env
    lab_server rootful
    export STUB_PODMAN=1
    refuses_backup rootful --all
    assert_output_contains "Podman"
}

@test "backup.sh --scheduled: an engine that answers as Podman is refused" {
    backup_env
    lab_server rootless
    export STUB_PODMAN=1
    refuses_backup rootless --scheduled
    assert_output_contains "Podman"
}

@test "backup.sh: Podman Engine plus Engine is refused too" {
    backup_env
    lab_server rootless
    export STUB_PODMAN=with-engine
    refuses_backup rootless --all
}

@test "backup.sh: an empty docker version answer is refused" {
    backup_env
    lab_server rootless
    export STUB_VERSION_EMPTY=1
    refuses_backup rootless --all
}

@test "backup.sh --test-remote: still works with no Docker at all" {
    backup_env
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootless"'
    write_env 'BACKUP_REMOTE=backup@nas.lan:/srv/b'
    stub rsync
    stub ssh
    export DOCKER_HOST=ssh://prod
    run script "" backup.sh --test-remote
    assert_success
    assert_called "ssh -o BatchMode=yes -o ConnectTimeout=15 backup@nas.lan"
    assert_output_contains "reachable and writable"
}

@test "backup.sh --test-remote: still works when the engine answers as Podman, and asks it nothing" {
    backup_env
    lab_server rootless
    write_env 'BACKUP_REMOTE=backup@nas.lan:/srv/b'
    stub rsync
    stub ssh
    export STUB_PODMAN=1
    run script "" backup.sh --test-remote
    assert_success
    assert_equal "$(cat "$ENDPOINT_LOG")" ""
}

@test "backup.sh --push: still copies the newest backup with no Docker at all" {
    backup_env
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootless"'
    write_env 'BACKUP_REMOTE=backup@nas.lan:/srv/b'
    mkdir -p "$BACKUP_DEST/ai-engineering-lab/20261101-100000"
    echo data > "$BACKUP_DEST/ai-engineering-lab/20261101-100000/ailab-postgres-data.tar.gz"
    stub rsync
    stub ssh 'exit 0'
    export DOCKER_HOST=ssh://prod
    run script "" backup.sh --push
    assert_success
    assert_called "rsync -a"
    assert_called "backup@nas.lan:/srv/b/ai-engineering-lab/"
}

@test "backup.sh --push: still works when the engine answers as Podman, and asks it nothing" {
    backup_env
    lab_server rootless
    write_env 'BACKUP_REMOTE=backup@nas.lan:/srv/b'
    mkdir -p "$BACKUP_DEST/ai-engineering-lab/20261101-100000"
    echo data > "$BACKUP_DEST/ai-engineering-lab/20261101-100000/ailab-postgres-data.tar.gz"
    stub rsync
    stub ssh 'exit 0'
    export STUB_PODMAN=1
    run script "" backup.sh --push
    assert_success
    assert_called "rsync -a"
    assert_equal "$(cat "$ENDPOINT_LOG")" ""
}

# ── 13. The menu: Remove a stack ──────────────────────────────

# A two-server list that places PostgreSQL here, with the other server's ssh
# answering the list checks and taking the new copy.
menu_registry() {
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'stack postgres alpha' > "$HOME/.config/ai-engineering-lab/servers"
    stub ssh 'case "${*: -1}" in
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--receive*) cat > /dev/null; echo updated ;;
    *) exit 255 ;;
esac'
}
registry_file() { echo "$HOME/.config/ai-engineering-lab/servers"; }

# menu_remove <0 keep data | 1 delete everything> — the menu's Remove a stack on
# a server where only PostgreSQL is installed, with the real library behind it.
# Prints ENV-UNCHANGED when the menu process's own Docker environment is as it
# was, and the status the removal step left in STEP_RC.
menu_remove() {
    local defs
    defs=$(fns ai-engineering-lab.sh states_or_explain default_int_trap run_guarded run_step remove_stack_menu)
    if grep -qE '^on_lab_docker\(\) \{' "$REPO_ROOT/ai-engineering-lab.sh"; then
        defs+=$'\n'$(fns ai-engineering-lab.sh on_lab_docker)
    elif grep -qE '^on_lab_docker\(\)' "$REPO_ROOT/ai-engineering-lab.sh"; then
        defs+=$'\n'$(grep -E '^on_lab_docker\(\)' "$REPO_ROOT/ai-engineering-lab.sh")
    fi
    HOW=$1 run lib "$defs"'
STATES_KNOWN=true
DESTRUCTIVE_TAG="(!)"
PICK=-1
stack_installed() { [ "$1" = postgres ]; }
pick() { if [ "$1" = "Remove which stack?" ]; then PICK=0; else PICK=$HOW; fi; }
ui_confirm() { return 0; }
repaint_header() { :; }
env_line() {
    echo "DOCKER_HOST=${DOCKER_HOST-unset} DOCKER_CONTEXT=${DOCKER_CONTEXT-unset} DOCKER_TLS=${DOCKER_TLS-unset} PINNED=$(export -p | grep -c _AI_ENGINEERING_LAB_ENDPOINT_PINNED || true)"
}
load_config
before=$(env_line)
remove_stack_menu
after=$(env_line)
if [ "$before" = "$after" ]; then echo ENV-UNCHANGED; else echo "ENV-CHANGED: $before -> $after"; fi
echo "STEP_RC=$STEP_RC"'
}

# menu_server <rootless|rootful> — a server with PostgreSQL installed and placed here.
menu_server() {
    lab_server "$1"
    menu_registry
}

@test "menu Remove a stack, keep data: rootless Docker only reaches its own socket whatever the environment says" {
    local sc ep
    menu_server rootless
    ep=$(lab_endpoint_of rootless)
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        lab_state
        menu_remove 0
        assert_success
        assert_output_contains "Done."
        assert_output_contains "ENV-UNCHANGED"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE '^compose ' "$ENDPOINT_LOG" || _fail "$sc: nothing was taken down" "output: $output"
    done
}

@test "menu Remove a stack, keep data: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    local sc ep
    menu_server rootful
    ep=$(lab_endpoint_of rootful)
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        lab_state
        menu_remove 0
        assert_success
        assert_output_contains "ENV-UNCHANGED"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE '^compose ' "$ENDPOINT_LOG" || _fail "$sc: nothing was taken down" "output: $output"
    done
}

@test "menu Remove a stack, delete everything: rootless Docker only reaches its own socket whatever the environment says" {
    local sc ep
    menu_server rootless
    ep=$(lab_endpoint_of rootless)
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        lab_state
        menu_registry
        menu_remove 1
        assert_success
        assert_output_contains "Done."
        assert_output_contains "ENV-UNCHANGED"
        assert_output_contains "STEP_RC=0"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE '^(rm |volume rm)' "$ENDPOINT_LOG" || _fail "$sc: nothing was deleted" "output: $output"
        # Fully removed with its data: off the server list too.
        ! grep -q "stack postgres" "$(registry_file)" || _fail "$sc: the list still has postgres" "$(cat "$(registry_file)")"
    done
}

@test "menu Remove a stack, delete everything: rootful Docker only reaches /var/run/docker.sock whatever the environment says" {
    local sc ep
    menu_server rootful
    ep=$(lab_endpoint_of rootful)
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        lab_state
        menu_registry
        menu_remove 1
        assert_success
        assert_output_contains "Done."
        assert_output_contains "ENV-UNCHANGED"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE '^(rm |volume rm)' "$ENDPOINT_LOG" || _fail "$sc: nothing was deleted" "output: $output"
        ! grep -q "stack postgres" "$(registry_file)" || _fail "$sc: the list still has postgres" "$(cat "$(registry_file)")"
    done
}

@test "menu Remove a stack: the menu process's own environment is unchanged with a foreign DOCKER_HOST and DOCKER_CONTEXT" {
    menu_server rootless
    scenario host_ssh "$(lab_endpoint_of rootless)"
    export DOCKER_CONTEXT=prod
    menu_remove 1
    assert_output_contains "ENV-UNCHANGED"
    run lib 'echo "${DOCKER_HOST-unset}"'
    assert_output "ssh://prod"
}

@test "menu Remove a stack, delete everything: when something is left the menu gets status 2, doesn't say Done and keeps the list" {
    local before
    menu_server rootless
    lab_state
    export STUB_REMOVE_FAILS=1
    before=$(cat "$(registry_file)")
    menu_remove 1
    assert_output_contains "STEP_RC=2"
    assert_output_contains "exit code 2"
    refute_output_contains "Done."
    assert_equal "$(cat "$(registry_file)")" "$before"
    assert_only_lab_socket left "$(lab_endpoint_of rootless)"
}

@test "menu Remove a stack, delete everything: that holds when a foreign DOCKER_HOST is set" {
    menu_server rootless
    scenario host_ssh "$(lab_endpoint_of rootless)"
    export STUB_REMOVE_FAILS=1
    menu_remove 1
    assert_output_contains "STEP_RC=2"
    refute_output_contains "Done."
    assert_output_contains "ENV-UNCHANGED"
    assert_only_lab_socket left "$(lab_endpoint_of rootless)"
}

# The lab's own socket answers as Podman: nothing is removed.
menu_refuses() {  # <mode> <how>
    local before
    menu_server "$1"
    before=$(cat "$(registry_file)")
    export STUB_PODMAN="${PODMAN_KIND:-1}"
    menu_remove "$2"
    refute_output_contains "Done."
    assert_output_contains "ENV-UNCHANGED"
    [[ "${output,,}" == *podman* ]] || _fail "the output doesn't mention Podman" "output: $output"
    ! grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "something was deleted" "$(cat "$ENDPOINT_LOG")"
    assert_equal "$(grep -cE '^(rm|rmi|stop|--force|prune|delete)( |$)' "$STUB_LOG" || true)" 0
    assert_only_lab_socket podman "$(lab_endpoint_of "$1")"
    [ -f "$(compose_dir)/postgres/compose.yaml" ] || _fail "the stack's definition was removed"
    assert_equal "$(cat "$(registry_file)")" "$before"
    ! grep -q "STEP_RC=0" <<< "$output" || _fail "the step reported success"
}

@test "menu Remove a stack, keep data: an engine that answers as Podman changes nothing (rootless)" {
    menu_refuses rootless 0
}

@test "menu Remove a stack, keep data: an engine that answers as Podman changes nothing (rootful)" {
    menu_refuses rootful 0
}

@test "menu Remove a stack, delete everything: an engine that answers as Podman changes nothing (rootless)" {
    menu_refuses rootless 1
}

@test "menu Remove a stack, delete everything: an engine that answers as Podman changes nothing (rootful)" {
    menu_refuses rootful 1
}

@test "menu Remove a stack, delete everything: Podman Engine plus Engine changes nothing" {
    PODMAN_KIND=with-engine menu_refuses rootless 1
}

@test "menu Remove a stack, delete everything: an empty docker version answer changes nothing" {
    local before
    menu_server rootless
    before=$(cat "$(registry_file)")
    export STUB_VERSION_EMPTY=1
    menu_remove 1
    refute_output_contains "Done."
    ! grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "something was deleted" "$(cat "$ENDPOINT_LOG")"
    assert_equal "$(cat "$(registry_file)")" "$before"
}

@test "menu Remove a stack: an engine that answers as Podman on the lab's socket, with a foreign DOCKER_HOST set, reaches nothing else" {
    menu_server rootless
    scenario host_tcp "$(lab_endpoint_of rootless)"
    export STUB_PODMAN=1
    menu_remove 1
    refute_output_contains "Done."
    assert_output_contains "ENV-UNCHANGED"
    assert_only_lab_socket podman "$(lab_endpoint_of rootless)"
    ! grep -qE "$DELETING" "$ENDPOINT_LOG" || _fail "something was deleted" "$(cat "$ENDPOINT_LOG")"
}

# ── 14. migrate.sh ────────────────────────────────────────────

# alpha (this server, rootless Docker, PostgreSQL installed) and beta, the
# destination. ssh runs the commands meant for beta for real, in a repository
# folder ($DEST_REPO) on this machine, unless they would write data there (the
# volume transfer and the installer): those are only logged, in $SSH_CMDS.
# $REMOTE_ENGINE=podman makes beta's engine answer as Podman.
migrate_registry() {
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        "server beta 10.0.0.2 ops $DEST_REPO" \
        'stack postgres alpha' > "$HOME/.config/ai-engineering-lab/servers"
}

migrate_setup() {  # [destination repo folder]
    DEST_REPO="${1:-$REPO_ROOT}"
    export SSH_CMDS="$BATS_TEST_TMPDIR/ssh-commands.log"
    : > "$SSH_CMDS"
    lab_server rootless
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    migrate_registry
    stub ssh 'last="${*: -1}"
printf "%s\n" "$last" >> "$SSH_CMDS"
case "$last" in
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--receive*) cat > /dev/null; echo updated ;;
    *tar*xzf* | */scripts/install-*) cat > /dev/null ;;
    *) STUB_PODMAN="${REMOTE_ENGINE:-}" bash -c "$last" < /dev/null ;;
esac'
    # gum picks the first entry; MIGRATE_CONFIRM=no answers the confirmation "no".
    stub gum 'case "$1" in
    style) printf "%s\n" "${@: -1}" ;;
    choose|filter) head -n 1 ;;
    confirm) [ "${MIGRATE_CONFIRM:-yes}" = yes ] ;;
esac'
    unset AI_ENGINEERING_LAB_NO_GUM
}

migrate_run() { timeout 120 bash "$REPO_ROOT/scripts/migrate.sh" < /dev/null; }

# Nothing on the source was stopped, read for transfer or changed.
assert_migrate_untouched() {
    ! grep -qE '^(stop|start|run|rm|rmi|compose|volume rm|volume create) ' "$ENDPOINT_LOG" \
        || _fail "$1: the source was touched" "$(cat "$ENDPOINT_LOG")"
    refute_called "docker stop"
    refute_called "gum confirm"
    ! grep -qE 'tar|/scripts/install-' "$SSH_CMDS" || _fail "$1: data was sent or installed" "$(cat "$SSH_CMDS")"
}

@test "migrate.sh: a whole migration reaches only the lab's socket whatever the environment says" {
    local sc ep
    migrate_setup
    ep=$(lab_endpoint_of rootless)
    for sc in "${OTHER_ENDPOINTS[@]}"; do
        scenario "$sc" "$ep"
        : > "$ENDPOINT_LOG"
        : > "$TLS_LOG"
        : > "$SSH_CMDS"
        lab_state
        migrate_registry
        run migrate_run
        assert_success
        assert_output_contains "Migration complete"
        assert_only_lab_socket "$sc" "$ep"
        grep -qE '^stop ailab-postgres' "$ENDPOINT_LOG" || _fail "$sc: the source was never stopped" "output: $output"
        grep -qE '^run --rm -v ailab-postgres-data:/data:ro' "$ENDPOINT_LOG" || _fail "$sc: no volume was read" "output: $output"
    done
}

@test "migrate.sh: the remote query and every remote command that writes data call use_lab_docker_endpoint first" {
    local cmd before n_query=0 n_write=0 re='engine(\\)? '
    migrate_setup
    run migrate_run
    assert_success
    assert_output_contains "Migration complete"
    while IFS= read -r cmd; do
        case "$cmd" in
            *--print | *--receive* | *--probe | *"test -x"*) continue ;;
        esac
        if [[ "$cmd" =~ $re ]]; then
            [[ "$cmd" == *use_lab_docker_endpoint* ]] || _fail "a remote engine command doesn't pin the lab's Docker:" "$cmd"
            before=${cmd%%use_lab_docker_endpoint*}
            [[ ! "$before" =~ $re ]] || _fail "the remote command uses the engine before pinning it:" "$cmd"
            case "$cmd" in *tar*xzf*) n_write=$((n_write + 1)) ;; *) n_query=$((n_query + 1)) ;; esac
        fi
        case "$cmd" in
            */scripts/install-*)
                [[ "$cmd" == *use_lab_docker_endpoint* ]] || _fail "the remote installer doesn't pin the lab's Docker:" "$cmd"
                before=${cmd%%use_lab_docker_endpoint*}
                [[ "$before" != */scripts/install-* ]] || _fail "the installer runs before pinning:" "$cmd"
                n_write=$((n_write + 1)) ;;
        esac
    done < "$SSH_CMDS"
    [ "$n_query" -ge 1 ] || _fail "no remote query was seen" "$(cat "$SSH_CMDS")"
    [ "$n_write" -ge 2 ] || _fail "expected a transfer and an installer, saw $n_write" "$(cat "$SSH_CMDS")"
}

@test "migrate.sh: a source engine that answers as Podman is refused before anything is stopped" {
    migrate_setup
    export STUB_PODMAN=1
    run migrate_run
    assert_failure 1
    assert_output_contains "Podman"
    assert_migrate_untouched podman
    assert_only_lab_socket podman "$(lab_endpoint_of rootless)"
}

@test "migrate.sh: Podman Engine plus Engine on the source is refused too" {
    migrate_setup
    export STUB_PODMAN=with-engine
    run migrate_run
    assert_failure 1
    assert_migrate_untouched podman
}

@test "migrate.sh: a source whose docker version answers with nothing is refused before anything is stopped" {
    migrate_setup
    export STUB_VERSION_EMPTY=1
    run migrate_run
    assert_failure 1
    assert_migrate_untouched empty
}

@test "migrate.sh: a source whose docker version fails is refused before anything is stopped" {
    migrate_setup
    export STUB_VERSION_FAILS=1
    run migrate_run
    assert_failure 1
    assert_migrate_untouched fails
}

@test "migrate.sh: a Podman source behind a foreign DOCKER_HOST is refused and nothing reaches the foreign engine" {
    migrate_setup
    scenario host_ssh "$(lab_endpoint_of rootless)"
    export STUB_PODMAN=1
    run migrate_run
    assert_failure 1
    assert_migrate_untouched podman
    assert_only_lab_socket podman "$(lab_endpoint_of rootless)"
}

@test "migrate.sh: a destination whose engine answers as Podman is refused before anything is stopped, naming it" {
    migrate_setup
    export REMOTE_ENGINE=podman
    run migrate_run
    assert_failure 1
    assert_output_contains "beta"
    [[ "${output,,}" == *podman* ]] || _fail "the output doesn't mention Podman" "output: $output"
    assert_migrate_untouched dest-podman
}

@test "migrate.sh: a destination with Podman Engine plus Engine is refused too" {
    migrate_setup
    export REMOTE_ENGINE=with-engine
    run migrate_run
    assert_failure 1
    assert_output_contains "beta"
    assert_migrate_untouched dest-podman
}

# The destination's copy of the repository is older: its library has no
# use_lab_docker_endpoint, so what runs there could reach any Docker.
old_destination_repo() {
    local old="$BATS_TEST_TMPDIR/old-repo"
    mkdir -p "$old"
    cp -R "$REPO_ROOT/scripts" "$old/scripts"
    awk '
        /^use_lab_docker_endpoint\(\) \{/ { skip = 1 }
        !skip { print }
        skip && /^\}/ { skip = 0 }
    ' "$REPO_ROOT/scripts/lib-ai-engineering-lab.sh" > "$old/scripts/lib-ai-engineering-lab.sh"
    ! grep -q '^use_lab_docker_endpoint()' "$old/scripts/lib-ai-engineering-lab.sh" || return 1
    echo "$old"
}

@test "migrate.sh: a destination on an older version without use_lab_docker_endpoint is refused before anything is stopped, saying to update it" {
    local old
    old=$(old_destination_repo)
    migrate_setup "$old"
    run migrate_run
    assert_failure 1
    assert_output_contains "beta"
    [[ "${output,,}" == *update* ]] || _fail "the message doesn't say to update that server" "output: $output"
    assert_migrate_untouched old-dest
}

@test "migrate.sh: the repository on the destination at the current version is not refused as old" {
    migrate_setup
    MIGRATE_CONFIRM=no run migrate_run
    assert_success
    assert_output_contains "Aborted."
    assert_called "gum confirm"
    refute_called "docker stop"
}

# ssh as migrate_setup stubs it, except that whatever is sent as `tar xzf` (the
# volume transfer) fails after reading its input.
migrate_failing_transfer() {
    stub ssh 'last="${*: -1}"
printf "%s\n" "$last" >> "$SSH_CMDS"
case "$last" in
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--receive*) cat > /dev/null; echo updated ;;
    *tar*xzf*) cat > /dev/null; echo "remote tar: no space left" >&2; exit 1 ;;
    */scripts/install-*) cat > /dev/null ;;
    *) STUB_PODMAN="${REMOTE_ENGINE:-}" bash -c "$last" < /dev/null ;;
esac'
}

@test "migrate.sh: a failed volume transfer exits 1 and says the stack is stopped, the data intact and how to start it" {
    local before
    migrate_setup
    migrate_failing_transfer
    before=$(cat "$HOME/.config/ai-engineering-lab/servers")
    run migrate_run
    assert_failure 1
    grep -qE '^stop ailab-postgres' "$ENDPOINT_LOG" || _fail "the source was never stopped" "output: $output"
    assert_output_contains "is stopped on this server"
    assert_output_contains "data is intact"
    assert_output_contains "./scripts/install-postgres.sh"
    refute_output_contains "Migration complete"
    [ "$(cat "$HOME/.config/ai-engineering-lab/servers")" = "$before" ] || _fail "the registry changed" "$(cat "$HOME/.config/ai-engineering-lab/servers")"
    ! grep -q '/scripts/install-postgres' "$SSH_CMDS" || _fail "the destination installer ran after the failure" "$(cat "$SSH_CMDS")"
}

@test "migrate.sh: when the destination's Docker check fails, the whole remote output is shown" {
    migrate_setup
    stub ssh 'last="${*: -1}"
printf "%s\n" "$last" >> "$SSH_CMDS"
case "$last" in
    *engine*ps*-q*) printf "%s\n" "REMOTE-LINE-ONE" "REMOTE-LINE-TWO" "REMOTE-LINE-THREE"; exit 1 ;;
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--receive*) cat > /dev/null; echo updated ;;
    *tar*xzf* | */scripts/install-*) cat > /dev/null ;;
    *) STUB_PODMAN="${REMOTE_ENGINE:-}" bash -c "$last" < /dev/null ;;
esac'
    run migrate_run
    assert_failure 1
    assert_output_contains "Nothing was stopped"
    assert_output_contains "REMOTE-LINE-ONE"
    assert_output_contains "REMOTE-LINE-TWO"
    assert_output_contains "REMOTE-LINE-THREE"
    assert_migrate_untouched remote-check
}
