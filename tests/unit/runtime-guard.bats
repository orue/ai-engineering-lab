#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in the library shell; bats subshells
# A server whose .ai-engineering-lab.conf still says RUNTIME=podman: Podman is
# no longer supported, so the library reports `unsupported`, the guards exit 1,
# and no script changes the host or the record.

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
    # Docker is installed and answering, so only the record can be the problem.
    fake_runtime docker
    stub systemctl
    stub sudo '"$@"'
    stub apt-get
    stub dpkg-query 'exit 1'
    write_conf 'RUNTIME="podman"'
}

# The stub calls that would change the host or the stacks.
refute_changes() {
    local call
    for call in "docker rm" "docker volume" "docker compose" "docker network" \
        "docker image" "docker system" "docker run" "docker stop" "docker pull" \
        "apt-get" "systemctl disable" "systemctl stop" "systemctl start" \
        "systemctl enable" "systemctl restart" "systemctl mask" \
        "systemctl daemon-reload" "sudo"; do
        refute_called "$call" || return 1
    done
}

# ── Library ───────────────────────────────────────────────────

@test "runtime_status says unsupported for RUNTIME=podman" {
    run lib 'runtime_status'
    assert_success
    assert_output unsupported
}

@test "runtime_status says unsupported even when Docker is installed and running" {
    write_conf 'DOCKER_MODE="rootless"'
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    run lib 'runtime_status'
    assert_output unsupported
}

@test "runtime_status is still not-chosen with no RUNTIME line" {
    : > "$(conf_file)"
    write_conf 'DEPLOYMENT_MODE="single"'
    run lib 'runtime_status'
    assert_output not-chosen
}

@test "runtime_status is still not-chosen with no conf file" {
    rm -f "$(conf_file)"
    run lib 'runtime_status'
    assert_output not-chosen
}

@test "runtime_problem says Podman is no longer supported and points to the steps in docs/CONTAINER-RUNTIME.md" {
    run lib 'runtime_problem'
    assert_output_contains "Podman is no longer supported"
    assert_output_contains "docs/CONTAINER-RUNTIME.md"
}

@test "require_runtime exits 1 with the message" {
    run lib 'require_runtime; echo reached'
    assert_failure 1
    assert_output_contains "Podman is no longer supported"
    refute_output_contains reached
}

@test "exit_if_no_runtime exits 1, not 0, even though Docker is installed" {
    run lib 'exit_if_no_runtime "back up"; echo reached'
    assert_failure 1
    refute_output_contains reached
}

@test "exit_if_no_runtime exits 1 when nothing at all is installed" {
    unstub docker
    run lib 'exit_if_no_runtime "back up"; echo reached'
    assert_failure 1
    refute_output_contains reached
}

@test "require_reachable_runtime exits 1 without asking the runtime" {
    run lib 'require_reachable_runtime; echo reached'
    assert_failure 1
    assert_output_contains "Podman is no longer supported"
    refute_output_contains reached
    refute_called "docker ps"
}

@test "record_runtime_setup rootless doesn't overwrite RUNTIME=podman" {
    run lib 'record_runtime_setup rootless'
    assert_file_contains "$(conf_file)" 'RUNTIME="podman"'
    run grep -c '^RUNTIME=' "$(conf_file)"
    assert_output 1
}

@test "save_runtime_config doesn't drop RUNTIME=podman" {
    run lib 'save_runtime_config'
    assert_file_contains "$(conf_file)" 'RUNTIME="podman"'
    run grep -c '^RUNTIME=' "$(conf_file)"
    assert_output 1
}

@test "save_runtime_config keeps RUNTIME=podman after the conf was rewritten without it" {
    run lib 'echo "DEPLOYMENT_MODE=single" > "$AI_ENGINEERING_LAB_CONF"; save_runtime_config'
    run lib 'runtime_status'
    assert_output unsupported
}

# ── Scripts ───────────────────────────────────────────────────

@test "setup-docker.sh exits 1 with the message and leaves RUNTIME=podman" {
    run run_script setup-docker.sh --mode rootless --yes
    assert_failure 1
    assert_output_contains "Podman is no longer supported"
    assert_file_contains "$(conf_file)" 'RUNTIME="podman"'
    refute_changes
}

@test "setup-docker.sh changes nothing under HOME" {
    before=$(snapshot)
    run run_script setup-docker.sh --mode rootful --yes
    assert_failure 1
    assert_equal "$(snapshot)" "$before"
}

@test "reset.sh exits 1 and changes nothing" {
    run run_script reset.sh
    assert_failure 1
    refute_changes
}

@test "destroy.sh exits 1 and changes nothing" {
    run run_script destroy.sh
    assert_failure 1
    refute_changes
}

@test "update.sh exits 1 and changes nothing" {
    run run_script update.sh
    assert_failure 1
    refute_changes
}

@test "backup.sh exits 1 and changes nothing" {
    run run_script backup.sh
    assert_failure 1
    refute_changes
}

@test "uninstall-runtime.sh exits 1 and changes nothing" {
    run run_script uninstall-runtime.sh
    assert_failure 1
    refute_changes
}

@test "the scripts leave the conf as it was" {
    before=$(snapshot)
    run run_script reset.sh
    run run_script destroy.sh
    run run_script update.sh
    run run_script backup.sh
    run run_script uninstall-runtime.sh
    assert_equal "$(snapshot)" "$before"
}

# Every script that changes something, with arguments that get it past its
# option parsing, so a usage error can't stand in for the guard.
GUARDED_SCRIPTS=(
    "restore.sh --all --from BACKUP --yes"
    "restore.sh --state --from BACKUP --yes"
    "migrate.sh"
    "upgrade.sh"
    "start-fresh.sh --yes --keep-data"
    "update-runtime.sh --update"
    "upgrade-os.sh --lts"
    "network-access.sh set 127.0.0.1"
    "backup-schedule.sh enable"
    "backup-schedule.sh apply"
    "install-postgres.sh"
)

@test "every changing script refuses RUNTIME=podman and changes nothing" {
    local backup="$BATS_TEST_TMPDIR/backup" entry before
    mkdir -p "$backup"
    stub do-release-upgrade
    before=$(snapshot)
    for entry in "${GUARDED_SCRIPTS[@]}"; do
        local -a words
        read -ra words <<< "${entry//BACKUP/$backup}"
        run run_script "${words[@]}"
        [ "$status" -eq 1 ] || _fail "$entry: expected status 1, got $status" "output: $output"
        [[ "$output" == *"Podman is no longer supported"* ]] \
            || _fail "$entry: no 'Podman is no longer supported' in the output" "output: $output"
        refute_changes || _fail "$entry: changed the host"
        refute_called "do-release-upgrade" || _fail "$entry: ran do-release-upgrade"
        [ "$(snapshot)" = "$before" ] || _fail "$entry: changed files under HOME"
    done
}

@test "network-access.sh status and backup-schedule.sh status/disable aren't refused" {
    local entry
    for entry in "network-access.sh status" "backup-schedule.sh status" \
        "backup-schedule.sh disable"; do
        local -a words
        read -ra words <<< "$entry"
        run run_script "${words[@]}"
        [[ "$output" != *"Podman is no longer supported"* ]] \
            || _fail "$entry: was refused" "output: $output"
    done
}

@test "record_runtime_setup rootless records RUNTIME=docker and DOCKER_MODE=rootless" {
    : > "$(conf_file)"
    run lib 'record_runtime_setup rootless'
    assert_success
    run lib 'get_config_value RUNTIME; get_config_value DOCKER_MODE'
    assert_output_contains "docker"
    assert_output_contains "rootless"
    run grep -c '^RUNTIME=' "$(conf_file)"
    assert_output 1
}
