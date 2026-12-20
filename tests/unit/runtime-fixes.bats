#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in the library shell; bats subshells
# Fixes from the Docker-only review: setup-docker.sh clears a failed removal's
# marker, the uninstall never treats Podman's docker shim as Docker, migrate.sh
# refuses a destination whose runtime isn't usable, and the UFW note.
# cspell:words getent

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
# `docker rm` or `docker system prune` would delete Podman's data.
podman_shim_host() {
    stub docker 'if [ "${1:-}" = --version ]; then echo "podman version 5.0.3"; exit 0; fi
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
    refute_called "docker rm"
    refute_called "docker system"
    refute_called "docker volume"
    refute_called "docker image"
    refute_called "docker network"
    refute_called "docker run"
}

@test "uninstall-runtime.sh: with the shim, the plan doesn't include removing containers or pruning" {
    podman_shim_host
    run run_script uninstall-runtime.sh --dry-run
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
