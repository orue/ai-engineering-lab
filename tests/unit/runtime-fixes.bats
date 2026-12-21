#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in the library shell; bats subshells
# Fixes from the Docker-only review: setup-docker.sh clears a failed removal's
# marker, the uninstall never treats Podman's docker shim as Docker, migrate.sh
# refuses a destination whose runtime isn't usable, and the second round of
# review fixes: a foreign DOCKER_HOST, an engine that answers as Podman, and a
# `docker` that is a Podman binary no package owns.
# cspell:words getent delet remov

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
}

# ── S3: setup-docker.sh and RUNTIME_REMOVAL_INCOMPLETE ────────

# A host where setup-docker.sh can run to the end: every host-changing command
# is a stub that only logs. Docker is rootless; its `run` answers $RUN_RC.
setup_host() {
    stub sudo
    stub apt-get
    stub curl
    stub systemctl
    stub loginctl 'echo Linger=yes'
    stub getent
    stub usermod
    stub dockerd-rootless-setuptool.sh
    stub dpkg-query 'exit 1'
    stub dpkg
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    mkdir -p "$XDG_RUNTIME_DIR"
    fake_runtime docker "" 'case "$1" in run) exit "${RUN_RC:-0}" ;; esac'
    write_state 'RUNTIME_REMOVAL_INCOMPLETE=docker'
}

@test "setup-docker.sh: a successful run clears RUNTIME_REMOVAL_INCOMPLETE" {
    setup_host
    run run_script setup-docker.sh --mode rootless --yes
    assert_success
    assert_output_contains "Docker setup complete"
    run lib 'get_state RUNTIME_REMOVAL_INCOMPLETE || true'
    assert_output ""
    run grep -c RUNTIME_REMOVAL_INCOMPLETE "$(state_file)"
    assert_output 0
}

@test "setup-docker.sh: an install that fails leaves the marker" {
    setup_host
    stub sudo '[ "$1 $2 $3" = "apt-get install -y" ] && [ "$4" != ca-certificates ] && exit 100; exit 0'
    run run_script setup-docker.sh --mode rootless --yes
    assert_failure
    refute_output_contains "Docker setup complete"
    assert_file_contains "$(state_file)" 'RUNTIME_REMOVAL_INCOMPLETE=docker'
}

@test "setup-docker.sh: a failing hello-world test container leaves the marker" {
    setup_host
    export RUN_RC=1
    run run_script setup-docker.sh --mode rootless --yes
    refute_output_contains "Docker setup complete"
    assert_file_contains "$(state_file)" 'RUNTIME_REMOVAL_INCOMPLETE=docker'
}

@test "setup-docker.sh: a cancelled mode question leaves the marker" {
    setup_host
    stub gum 'case "$1" in style) printf "%s\n" "${@: -1}" ;; *) cat > /dev/null; exit 1 ;; esac'
    unset AI_ENGINEERING_LAB_NO_GUM
    run run_script setup-docker.sh
    assert_output_contains "Cancelled."
    assert_file_contains "$(state_file)" 'RUNTIME_REMOVAL_INCOMPLETE=docker'
}

# ── S4: uninstall-runtime.sh and Podman's docker shim ─────────

# `docker` is the podman-docker shim: it reports Podman's version and a real
# `docker rm` or `docker system prune` would delete Podman's data. As with
# real Podman, `docker info` works and `docker version --format ...` fails (the
# shim has no Docker-style server component list to give).
podman_shim_host() {
    stub docker 'if [ "${1:-}" = --version ]; then echo "podman version 5.0.3"; exit 0; fi
case "${1:-}" in
    version) echo "Error: unknown flag: --format" >&2; exit 125 ;;
    info) echo "host:"; echo "  arch: amd64"; exit 0 ;;
esac
exit 0'
    stub sudo
    stub systemctl 'exit 1'
    stub apt-get
    stub dpkg-query 'exit 1'
    stub getent
}

@test "uninstall-runtime.sh: with the podman-docker shim, a run calls no docker command" {
    podman_shim_host
    run run_script uninstall-runtime.sh --yes
    assert_success
    assert_output_contains "Docker is completely gone"
    refute_called "docker rm"
    refute_called "docker system"
    refute_called "docker volume"
    refute_called "docker image"
    refute_called "docker network"
    refute_called "docker run"
}

# A removal that was interrupted (the marker and RUNTIME=docker are still
# there), resumed on a host where Docker's packages are gone and only the
# shim is left.
@test "uninstall-runtime.sh: a resumed removal with the shim finishes, clears RUNTIME= and deletes through no docker command" {
    podman_shim_host
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootful"'
    write_state 'RUNTIME_REMOVAL_INCOMPLETE=docker'
    run run_script uninstall-runtime.sh --yes
    assert_success
    assert_output_contains "Docker is completely gone"
    run lib 'get_config_value RUNTIME || true'
    assert_output ""
    run grep -c '^RUNTIME=' "$(conf_file)"
    assert_output 0
    run lib 'get_state RUNTIME_REMOVAL_INCOMPLETE || true'
    assert_output ""
    refute_called "docker rm"
    refute_called "docker system"
    refute_called "docker volume"
    refute_called "docker image"
    refute_called "docker network"
    refute_called "docker container"
    refute_called "docker run"
    refute_called "docker compose"
}

@test "uninstall-runtime.sh: the shim's docker info works but docker version fails, as with real Podman" {
    podman_shim_host
    run docker info
    assert_success
    run docker version --format '{{.Server.Version}}'
    assert_failure
}

@test "uninstall-runtime.sh: with the shim, the plan doesn't include removing containers or pruning" {
    podman_shim_host
    run run_script uninstall-runtime.sh --dry-run
    assert_success
    assert_output_contains "Nothing to remove"
    refute_output_contains "docker system prune"
    refute_output_contains "Remove all containers"
    refute_called "docker rm"
    refute_called "docker system"
}

@test "uninstall-runtime.sh --verify: the shim isn't reported as Docker left behind" {
    podman_shim_host
    run run_script uninstall-runtime.sh --verify
    refute_output_contains "✗ command -v docker"
    assert_output_contains "✓ command -v docker finds nothing"
}

@test "uninstall-runtime.sh --verify: a real Docker is still reported as left behind" {
    fake_runtime docker
    stub sudo
    stub systemctl 'exit 1'
    stub dpkg-query 'exit 1'
    run run_script uninstall-runtime.sh --verify
    assert_output_contains "✗ command -v docker finds nothing"
}

# ── Second round: foreign DOCKER_HOST, Podman answering as the engine ──

# Everything uninstall-runtime.sh may call on the host is a stub that only logs.
uninstall_host() {
    stub sudo
    stub systemctl 'exit 1'
    stub apt-get
    stub dpkg-query 'exit 1'
    stub getent
}

# Rootful Docker needs /var/run/docker.sock, which can't be faked: with a real
# socket the script would call `sudo docker`.
skip_with_docker_socket() {
    [ ! -e /var/run/docker.sock ] || skip "needs a host without /var/run/docker.sock"
}

# A Docker that answers. Every call it gets is logged to $HOSTS_LOG with the
# DOCKER_HOST it saw ("--version" is answered before the body, so isn't there).
# DAEMON_DOWN=1 makes the calls that need the daemon fail, `docker version`
# included: the real CLI exits 1 when it can't reach the server.
docker_logging_hosts() {
    export HOSTS_LOG="$BATS_TEST_TMPDIR/hosts.log"
    : > "$HOSTS_LOG"
    fake_runtime docker "" 'echo "$* host=${DOCKER_HOST-unset}" >> "$HOSTS_LOG"
if [ -n "${DAEMON_DOWN:-}" ]; then
    case "$1" in version|info|ps|rm|system) exit 1 ;; esac
fi
if [ "$1" = version ]; then
    source "$REPO_ROOT/tests/fixtures/engine-version.sh"
    shift
    engine_version_answer "$@"
    exit
fi
[ "$*" != "ps -aq" ] || echo abc123
exit 0'
}

# Docker's CLI against an engine that answers as Podman (e.g. /run/docker.sock
# is a link to Podman's socket): `docker version` names a Podman Engine server.
podman_engine() {
    export STUB_PODMAN=1
    fake_runtime docker "" '[ "$*" != "ps -aq" ] || echo abc123
exit 0'
}

# Every call that deletes something, from docker or the host.
refute_any_deleting_call() {
    refute_called "docker rm"
    refute_called "docker container rm"
    refute_called "docker system"
    refute_called "docker volume"
    refute_called "docker image"
    refute_called "docker network"
    refute_called "docker run"
    refute_called "docker compose"
    refute_called "purge"
    refute_called "rm -rf"
    refute_called "sudo systemctl"
    refute_called "groupdel"
}

# No deleting call went to the foreign Podman socket.
refute_foreign_docker_host() {
    [ "$(grep -c 'podman.sock' "$HOSTS_LOG")" = 0 ] \
        || _fail "a call reached the foreign DOCKER_HOST" "$(cat "$HOSTS_LOG")"
}

# Both the container removal and the prune ran, each against host <$1>.
assert_deleting_calls_ran_against() {
    local line seen=0
    while IFS= read -r line; do
        case "$line" in
            "rm "*|"system prune"*)
                seen=$((seen + 1))
                [[ "$line" == *" host=$1" ]] || _fail "ran against the wrong host: $line"
                ;;
        esac
    done < "$HOSTS_LOG"
    [ "$seen" -eq 2 ] || _fail "expected the rm and the prune, saw $seen" "$(cat "$HOSTS_LOG")"
}

@test "uninstall-runtime.sh: with Docker answering, it removes the containers and prunes" {
    skip_with_docker_socket
    uninstall_host
    docker_logging_hosts
    run run_script uninstall-runtime.sh --yes
    assert_called "docker rm -f abc123"
    assert_called "docker system prune -a -f --volumes"
    assert_deleting_calls_ran_against "unix:///var/run/docker.sock"
}

@test "uninstall-runtime.sh: with the daemon stopped it skips the removal and the prune" {
    skip_with_docker_socket
    uninstall_host
    docker_logging_hosts
    export DAEMON_DOWN=1
    run run_script uninstall-runtime.sh --yes
    refute_called "docker rm"
    refute_called "docker system"
    refute_called "docker volume"
    refute_called "docker image"
    refute_called "docker network"
}

@test "uninstall-runtime.sh: the dry run says the daemon can't be reached" {
    skip_with_docker_socket
    uninstall_host
    docker_logging_hosts
    export DAEMON_DOWN=1
    run run_script uninstall-runtime.sh --dry-run
    assert_output_contains "daemon not reachable"
    refute_called "docker rm"
    refute_called "docker system"
}

@test "uninstall-runtime.sh --verify: Docker with a stopped daemon is still reported as left behind" {
    uninstall_host
    docker_logging_hosts
    export DAEMON_DOWN=1
    run run_script uninstall-runtime.sh --verify
    assert_failure
    assert_output_contains "✗ command -v docker finds nothing"
}

@test "uninstall-runtime.sh: rootless Docker's removal and prune go to the rootless socket" {
    uninstall_host
    docker_logging_hosts
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    run run_script uninstall-runtime.sh --yes
    assert_deleting_calls_ran_against "unix://$XDG_RUNTIME_DIR/docker.sock"
}

@test "uninstall-runtime.sh: a foreign Podman DOCKER_HOST is ignored, rootful Docker uses its own socket" {
    skip_with_docker_socket
    uninstall_host
    docker_logging_hosts
    export DOCKER_HOST=unix:///run/user/1000/podman/podman.sock
    run run_script uninstall-runtime.sh --yes
    refute_foreign_docker_host
    # Docker's own socket, set explicitly.
    assert_deleting_calls_ran_against "unix:///var/run/docker.sock"
}

@test "uninstall-runtime.sh: a foreign Podman DOCKER_HOST is ignored, rootless Docker uses its own socket" {
    uninstall_host
    docker_logging_hosts
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    export DOCKER_HOST=unix:///run/user/1000/podman/podman.sock
    run run_script uninstall-runtime.sh --yes
    refute_foreign_docker_host
    assert_deleting_calls_ran_against "unix://$XDG_RUNTIME_DIR/docker.sock"
}

@test "uninstall-runtime.sh: an engine that answers as Podman is refused, nothing changes" {
    skip_with_docker_socket
    uninstall_host
    podman_engine
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootful"'
    write_state 'DOCKER_GROUP_CREATED_BY_AI_ENGINEERING_LAB=yes'
    local conf state
    conf=$(cat "$(conf_file)")
    state=$(cat "$(state_file)")
    run run_script uninstall-runtime.sh --yes
    assert_failure 1
    assert_output_contains "Podman"
    refute_any_deleting_call
    assert_equal "$(cat "$(conf_file)")" "$conf"
    assert_equal "$(cat "$(state_file)")" "$state"
}

@test "uninstall-runtime.sh: the plan for an engine answering as Podman has no removal either" {
    skip_with_docker_socket
    uninstall_host
    podman_engine
    run run_script uninstall-runtime.sh --dry-run
    refute_output_contains "docker system prune"
    refute_any_deleting_call
}

# `docker` is a link to a podman binary that no package owns: it is Podman's,
# not a Docker built from source, so it is never offered for deletion.
podman_binary_behind_docker() {
    mkdir -p "$BATS_TEST_TMPDIR/podman-real/bin"
    printf '%s\n' '#!/usr/bin/env bash' \
        'if [ "${1:-}" = --version ]; then echo "podman version 5.0.3"; fi' \
        'exit 0' > "$BATS_TEST_TMPDIR/podman-real/bin/podman"
    chmod +x "$BATS_TEST_TMPDIR/podman-real/bin/podman"
    ln -s "$BATS_TEST_TMPDIR/podman-real/bin/podman" "$STUB_BIN/docker"
}

@test "uninstall-runtime.sh: a docker link to an unowned podman binary isn't in the plan" {
    uninstall_host
    podman_binary_behind_docker
    run run_script uninstall-runtime.sh --dry-run
    assert_success
    refute_output_contains "$BATS_TEST_TMPDIR/podman-real"
    refute_output_contains "not installed with apt"
    refute_output_contains "$STUB_BIN/docker"
}

@test "uninstall-runtime.sh: a docker link to an unowned podman binary isn't deleted" {
    uninstall_host
    podman_binary_behind_docker
    run run_script uninstall-runtime.sh --yes
    refute_called "podman-real"
    refute_called "$STUB_BIN/docker"
    refute_output_contains "$BATS_TEST_TMPDIR/podman-real"
    [ -x "$BATS_TEST_TMPDIR/podman-real/bin/podman" ]
}

@test "uninstall-runtime.sh: a real Docker binary no package owns is still named in the plan" {
    uninstall_host
    mkdir -p "$BATS_TEST_TMPDIR/real/bin"
    printf '%s\n' '#!/usr/bin/env bash' \
        'if [ "${1:-}" = --version ]; then echo "Docker version 29.1.2, build abc1234"; fi' \
        'if [ "${1:-}" = version ]; then source "$REPO_ROOT/tests/fixtures/engine-version.sh"; shift; engine_version_answer "$@"; exit; fi' \
        'exit 0' > "$BATS_TEST_TMPDIR/real/bin/docker"
    chmod +x "$BATS_TEST_TMPDIR/real/bin/docker"
    ln -s "$BATS_TEST_TMPDIR/real/bin/docker" "$STUB_BIN/docker"
    run run_script uninstall-runtime.sh --dry-run
    assert_output_contains "not installed with apt"
    assert_output_contains "Kept Docker 29.1.2 at"
}

# The first `docker` on PATH is a real one, a later one links to a Podman binary
# that no package owns (a podman-docker leftover): only the real one is Docker's
# to be named and offered.
real_docker_then_podman_link() {
    mkdir -p "$BATS_TEST_TMPDIR/real/bin" "$BATS_TEST_TMPDIR/later"
    printf '%s\n' '#!/usr/bin/env bash' \
        'if [ "${1:-}" = --version ]; then echo "Docker version 29.1.2, build abc1234"; fi' \
        'if [ "${1:-}" = version ]; then source "$REPO_ROOT/tests/fixtures/engine-version.sh"; shift; engine_version_answer "$@"; exit; fi' \
        'exit 0' > "$BATS_TEST_TMPDIR/real/bin/docker"
    chmod +x "$BATS_TEST_TMPDIR/real/bin/docker"
    ln -s "$BATS_TEST_TMPDIR/real/bin/docker" "$STUB_BIN/docker"
    mkdir -p "$BATS_TEST_TMPDIR/podman-real/bin"
    printf '%s\n' '#!/usr/bin/env bash' \
        'if [ "${1:-}" = --version ]; then echo "podman version 5.0.3"; fi' \
        'exit 0' > "$BATS_TEST_TMPDIR/podman-real/bin/podman"
    chmod +x "$BATS_TEST_TMPDIR/podman-real/bin/podman"
    ln -s "$BATS_TEST_TMPDIR/podman-real/bin/podman" "$BATS_TEST_TMPDIR/later/docker"
    export PATH="$PATH:$BATS_TEST_TMPDIR/later"
}

@test "uninstall-runtime.sh: a real docker first on PATH and a link to an unowned podman later: only the real one is in the plan" {
    uninstall_host
    real_docker_then_podman_link
    run run_script uninstall-runtime.sh --dry-run
    assert_success
    assert_output_contains "not installed with apt"
    assert_output_contains "Kept Docker 29.1.2 at $STUB_BIN/docker"
    refute_output_contains "more file"
    refute_output_contains "$BATS_TEST_TMPDIR/podman-real"
    refute_output_contains "$BATS_TEST_TMPDIR/later"
}

@test "uninstall-runtime.sh: a real docker first on PATH and a link to an unowned podman later: the podman binary is never deleted" {
    uninstall_host
    real_docker_then_podman_link
    run run_script uninstall-runtime.sh --yes
    refute_called "podman-real"
    refute_called "$BATS_TEST_TMPDIR/later"
    refute_output_contains "$BATS_TEST_TMPDIR/podman-real"
    assert_output_contains "Kept Docker 29.1.2 at $STUB_BIN/docker"
    [ -x "$BATS_TEST_TMPDIR/podman-real/bin/podman" ]
    [ -x "$BATS_TEST_TMPDIR/real/bin/docker" ]
}

# ── Second round: reset.sh with an engine that answers as Podman ──

# A server with every stack installed whose Docker CLI reaches a Podman engine:
# `docker version` names a Podman Engine server, everything else is the fake
# world's. Rootless, because the rootful socket can't be faked.
podman_engine_server() {
    rootless_docker_host
    fake_world docker
    exists container ailab-postgres
    exists volume ailab-postgres-data
    exists network ailab-net
    mv "$STUB_BIN/docker" "$STUB_BIN/wrapped-docker"
    cat > "$STUB_BIN/docker" << STUB
#!/usr/bin/env bash
if [ "\$1" = version ]; then
    printf '%s\n' "docker \$*" >> "\$STUB_LOG"
    source "\$REPO_ROOT/tests/fixtures/engine-version.sh"
    shift
    STUB_PODMAN=1 engine_version_answer "\$@"
    exit
fi
exec '$STUB_BIN/wrapped-docker' "\$@"
STUB
    chmod +x "$STUB_BIN/docker"
    stub sudo 'if [ "$1" = -n ]; then shift; fi; "$@"'
    stub ufw
}

# What a reset removes, in the stub log.
reset_changes() {
    grep -E '(^| )(rm|rmi|stop|start|down|prune|delete|--force)( |$)' "$STUB_LOG" || true
}

@test "reset.sh: an engine that answers as Podman is refused, whatever is asked, and nothing is removed" {
    local args before
    podman_engine_server
    before=$(snapshot)
    for args in "" "--yes" "--full" "--yes --full" "--yes --leftovers"; do
        # shellcheck disable=SC2086  # options on purpose
        run run_script reset.sh $args
        assert_failure 1
        assert_output_contains "Podman"
        refute_output_contains "Uninstall / reset complete"
        assert_equal "$(reset_changes)" ""
        assert_equal "$(snapshot)" "$before"
    done
    refute_called "docker system"
    refute_called "docker compose"
}

@test "reset.sh --dry-run: an engine that answers as Podman only warns, and changes nothing" {
    local before
    podman_engine_server
    before=$(snapshot)
    run run_script reset.sh --dry-run
    assert_success
    assert_output_contains "Podman"
    assert_output_contains "Dry run — nothing was changed."
    assert_equal "$(reset_changes)" ""
    assert_equal "$(snapshot)" "$before"
    run run_script reset.sh --dry-run --full
    assert_success
    assert_output_contains "Podman"
}

# ── S1: migrate.sh checks the destination's runtime first ─────

# alpha (this server) runs PostgreSQL and beta is the destination. ssh answers
# for beta: its registry copy, a passing repo check, and --probe from
# $BATS_TEST_TMPDIR/probe (exit 255 when the file is missing).
migrate_hosts() {
    rootless_docker_host
    fake_runtime docker "" 'case "$1 $2" in
    "container inspect") [ "$5" = ailab-postgres ] && echo running ;;
esac'
    write_conf 'THIS_SERVER="alpha"' 'DEPLOYMENT_MODE="multi"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        'server beta 10.0.0.2 ops /srv/lab' \
        'stack postgres alpha' > "$HOME/.config/ai-engineering-lab/servers"
    stub ssh 'case "${*: -1}" in
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--probe) [ -f "$BATS_TEST_TMPDIR/probe" ] || exit 255; cat "$BATS_TEST_TMPDIR/probe" ;;
    # The real Docker query on the destination: fails when the test asks it to.
    # The command arrives escaped (bash -c <printf %q text>): "engine\ ps".
    *docker*|*engine*ps*) [ ! -f "$BATS_TEST_TMPDIR/docker-query-fails" ] || exit 1
        echo "Docker Engine - Community" ;;
    *) exit 0 ;;
esac'
    # gum picks the first entry and answers confirmations "no".
    stub gum 'case "$1" in
    style) printf "%s\n" "${@: -1}" ;;
    choose|filter) head -n 1 ;;
    confirm) exit 1 ;;
esac'
    unset AI_ENGINEERING_LAB_NO_GUM
}

# dest_docker_query_fails — Docker on beta isn't reachable by the SSH user.
dest_docker_query_fails() { touch "$BATS_TEST_TMPDIR/docker-query-fails"; }

# dest_probe <line>... — what beta answers to servers.sh --probe.
dest_probe() { printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/probe"; }

migrate() { bash "$REPO_ROOT/scripts/migrate.sh" < /dev/null; }

# Nothing was asked and nothing on the source was touched.
assert_refused_untouched() {
    refute_called "gum confirm"
    refute_called "docker stop"
    refute_called "docker start"
    refute_called "docker rm"
    refute_called "docker run"
    refute_called "docker compose"
    refute_called "tar"
    refute_called "install-postgres"
}

@test "migrate.sh: a destination with Docker answering (runtime ok) goes on to the confirmation" {
    migrate_hosts
    dest_probe 'serial 4' 'mode multi' 'this beta' 'runtime ok docker'
    run migrate
    assert_success
    assert_called "gum confirm"
    assert_output_contains "Aborted."
    refute_called "docker stop"
    refute_called "docker run"
}

@test "migrate.sh: asks the destination for servers.sh --probe" {
    migrate_hosts
    dest_probe 'runtime ok docker'
    run migrate
    assert_called "ops@10.0.0.2"
    assert_called "scripts/servers.sh --probe"
}

@test "migrate.sh: refuses a destination that records Podman, naming it and the status" {
    migrate_hosts
    dest_probe 'serial 4' 'runtime unsupported podman'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_output_contains "unsupported"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination without Docker installed" {
    migrate_hosts
    dest_probe 'serial 4' 'runtime missing docker'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_output_contains "missing"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination with no runtime chosen" {
    migrate_hosts
    dest_probe 'serial 4' 'runtime not-chosen -'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_output_contains "not-chosen"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination whose Docker daemon is down" {
    migrate_hosts
    dest_probe 'serial 4' 'runtime daemon-down docker'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_output_contains "daemon-down"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination whose runtime needs sudo, naming it and the status" {
    migrate_hosts
    dest_probe 'serial 4' 'runtime needs-sudo docker'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_output_contains "needs-sudo"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination whose probe fails" {
    migrate_hosts
    rm -f "$BATS_TEST_TMPDIR/probe"
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination whose probe has no runtime line" {
    migrate_hosts
    dest_probe 'serial 4' 'mode multi' 'this beta'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination whose runtime answers as Podman, naming it" {
    migrate_hosts
    dest_probe 'serial 4' 'mode multi' 'this beta' 'runtime ok podman'
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    # Whatever the wording, it says what the destination runs.
    [[ "${output,,}" == *podman* ]] || _fail "the output doesn't mention Podman" "output: $output"
    assert_refused_untouched
}

@test "migrate.sh: refuses a destination with Docker (runtime ok) when its real Docker query fails" {
    migrate_hosts
    dest_probe 'serial 4' 'mode multi' 'this beta' 'runtime ok docker'
    dest_docker_query_fails
    run migrate
    assert_failure 1
    assert_output_contains "beta"
    assert_refused_untouched
}

@test "migrate.sh: with runtime ok docker and a working query it asks Docker there, then confirms" {
    migrate_hosts
    dest_probe 'serial 4' 'mode multi' 'this beta' 'runtime ok docker'
    run migrate
    assert_success
    [ "$(grep 'ssh ' "$STUB_LOG" | grep -cE 'docker|engine\\? ps')" -ge 1 ] \
        || _fail "the destination's Docker was never queried" "$(cat "$STUB_LOG")"
    assert_called "gum confirm"
    assert_output_contains "Aborted."
    refute_called "docker stop"
}

# The destination's SSH user may have `sh` (dash) as its login shell, which has
# no `source`: sshd runs the remote command as `sh -c "<command>"`. This ssh
# really does that, in this repository as the "remote" one.
@test "migrate.sh: the Docker query on the destination works when the SSH user's login shell is sh" {
    migrate_hosts
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 ops /srv/lab' \
        "server beta 10.0.0.2 ops $REPO_ROOT" \
        'stack postgres alpha' > "$HOME/.config/ai-engineering-lab/servers"
    stub ssh 'last="${*: -1}"
case "$last" in
    *--print) cat "$HOME/.config/ai-engineering-lab/servers" ;;
    *--probe) cat "$BATS_TEST_TMPDIR/probe" ;;
    *engine*ps*) rc=0; sh -c "$last" || rc=$?
        echo "$rc" > "$BATS_TEST_TMPDIR/remote-rc"; exit "$rc" ;;
    *) exit 0 ;;
esac'
    dest_probe 'serial 4' 'mode multi' 'this beta' 'runtime ok docker'
    run migrate
    assert_success
    assert_equal "$(cat "$BATS_TEST_TMPDIR/remote-rc")" 0
    assert_called "docker ps -q"
    assert_output_contains "Docker is ready on beta"
    assert_called "gum confirm"
    assert_output_contains "Aborted."
    refute_called "docker stop"
}

# ── The Podman check inside docker_prune_all ──────────────────

# The script's own check, before anything is planned, exits when the engine
# answers as Podman, so the one in docker_prune_all is never reached by a whole
# run. Run the function by itself.
@test "docker_prune_all: an engine that answers as Podman removes nothing and fails" {
    local defs
    podman_engine
    defs=$(fns scripts/uninstall-runtime.sh docker_prune_all)
    run lib "$defs"$'\n''docker_prune_all'
    assert_failure 1
    assert_output_contains "Podman"
    refute_any_deleting_call
}

@test "docker_prune_all: an engine that answers as Docker removes the containers and prunes" {
    local defs
    uninstall_host
    docker_logging_hosts
    defs=$(fns scripts/uninstall-runtime.sh docker_prune_all)
    run lib "$defs"$'\n''docker_prune_all'
    assert_success
    assert_called "docker rm -f abc123"
    assert_called "docker system prune -a -f --volumes"
}

@test "docker_prune_all: the engine answering as Docker first and as Podman later removes nothing" {
    local defs
    uninstall_host
    fake_runtime docker "" 'if [ "$1" = version ]; then
    n=$(cat "$BATS_TEST_TMPDIR/version-calls" 2>/dev/null || echo 0)
    echo $((n + 1)) > "$BATS_TEST_TMPDIR/version-calls"
    source "$REPO_ROOT/tests/fixtures/engine-version.sh"
    shift
    if [ "$n" -eq 0 ]; then engine_version_answer "$@"; else STUB_PODMAN=1 engine_version_answer "$@"; fi
    exit 0
fi
[ "$*" != "ps -aq" ] || echo abc123
exit 0'
    defs=$(fns scripts/uninstall-runtime.sh docker_prune_all)
    # The first query is the caller's: engine_is_podman is false there.
    run lib "$defs"$'\n''engine_is_podman || echo first-is-docker; docker_prune_all'
    assert_failure 1
    assert_output_contains "first-is-docker"
    assert_output_contains "Podman"
    refute_called "docker rm"
    refute_called "docker system"
}

# ── Stacks listed when Docker isn't installed ─────────────────

# Expected: with Docker missing (here: only Podman's docker shim), a stack that
# still has a deployed compose folder is named in the plan as data that will be
# deleted, as a warning. It never blocks: the dry run still succeeds and the
# "No project stacks depend on" line isn't printed. Wording is free; the test
# looks for the stack's key or name and a word for deletion.
@test "uninstall-runtime.sh: without Docker, a deployed compose folder is named in the plan" {
    podman_shim_host
    mkdir -p "$HOME/.config/ai-engineering-lab/compose/postgres"
    run run_script uninstall-runtime.sh --dry-run
    assert_success
    refute_output_contains "No project stacks depend on"
    refute_output_contains "Remove them first"
    echo "$output" | grep -i "postgres" | grep -Eiq "delet|remov|data|gone|lost"
}

@test "uninstall-runtime.sh: without Docker, a deployed compose folder doesn't refuse the run" {
    podman_shim_host
    mkdir -p "$HOME/.config/ai-engineering-lab/compose/postgres"
    run run_script uninstall-runtime.sh --yes
    assert_success
    refute_output_contains "No project stacks depend on"
    refute_output_contains "BLOCKED"
}

@test "uninstall-runtime.sh: without Docker and without compose folders, no stacks depend on it" {
    podman_shim_host
    run run_script uninstall-runtime.sh --dry-run
    assert_success
    assert_output_contains "No project stacks depend on"
}
