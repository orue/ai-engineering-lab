#!/usr/bin/env bats
# Under `set -o pipefail`, `cmd | grep -q x` fails when grep exits at the first
# match and cmd, still writing, dies of SIGPIPE. The checks below capture the
# output first, so a match on the first line of a large output still counts.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# A command stub: <first line>, then about a megabyte of filler (more than a
# pipe holds, so a writer piped into `grep -q` would still be writing).
big_output() {  # big_output <name> <first line> [exit status]
    stub "$1" "echo '$2'; yes filler | head -c 1000000; exit ${3:-0}"
}

@test "ufw_active: sees 'Status: active' on the first line of a large output" {
    big_output sudo "Status: active"
    run lib "$(fns scripts/upgrade-os.sh ufw_active)"$'\n''ufw_active'
    [ "$status" -eq 0 ]
}

@test "ufw_active: false when UFW is inactive" {
    stub sudo 'echo "Status: inactive"'
    run lib "$(fns scripts/upgrade-os.sh ufw_active)"$'\n''ufw_active'
    [ "$status" -ne 0 ]
}

@test "ufw_active: false when the command fails, even if it printed the match" {
    stub sudo 'echo "Status: active"; exit 1'
    run lib "$(fns scripts/upgrade-os.sh ufw_active)"$'\n''ufw_active'
    [ "$status" -ne 0 ]
}

@test "ufw_active: false with no output" {
    stub sudo 'exit 0'
    run lib "$(fns scripts/upgrade-os.sh ufw_active)"$'\n''ufw_active'
    [ "$status" -ne 0 ]
}

@test "pkg_installed: matches the status line of a large output" {
    big_output dpkg-query "install ok installed"
    run lib "$(fns scripts/uninstall-runtime.sh pkg_installed)"$'\n''pkg_installed docker-ce'
    [ "$status" -eq 0 ]
}

@test "pkg_installed: false for a removed package" {
    stub dpkg-query 'echo "deinstall ok config-files"'
    run lib "$(fns scripts/uninstall-runtime.sh pkg_installed)"$'\n''pkg_installed docker-ce'
    [ "$status" -ne 0 ]
}

@test "pkg_config_left: only a status starting with rc" {
    stub dpkg-query 'echo rc'
    run lib "$(fns scripts/uninstall-runtime.sh pkg_config_left)"$'\n''pkg_config_left docker-ce'
    [ "$status" -eq 0 ]
    stub dpkg-query 'echo ii'
    run lib "$(fns scripts/uninstall-runtime.sh pkg_config_left)"$'\n''pkg_config_left docker-ce'
    [ "$status" -ne 0 ]
}

@test "containerd_kept: whole-line match, containerd or containerd.io" {
    local defs
    defs=$(fns scripts/uninstall-runtime.sh containerd_kept)
    run lib "$defs"$'\n''KEPT_PKGS=(docker-ce containerd.io); containerd_kept'
    [ "$status" -eq 0 ]
    run lib "$defs"$'\n''KEPT_PKGS=(containerd); containerd_kept'
    [ "$status" -eq 0 ]
    run lib "$defs"$'\n''KEPT_PKGS=(containerd-extra docker-ce); containerd_kept'
    [ "$status" -ne 0 ]
    run lib "$defs"$'\n''KEPT_PKGS=(); containerd_kept'
    [ "$status" -ne 0 ]
}

@test "in_docker_group: matches the word docker in a large output" {
    big_output id "alice docker sudo"
    run lib "$(fns scripts/uninstall-runtime.sh in_docker_group)"$'\n''in_docker_group alice'
    [ "$status" -eq 0 ]
}

@test "in_docker_group: not for a longer word, nor when id fails" {
    local defs
    defs=$(fns scripts/uninstall-runtime.sh in_docker_group)
    stub id 'echo "alice dockerhub"'
    run lib "$defs"$'\n''in_docker_group alice'
    [ "$status" -ne 0 ]
    stub id 'echo "alice docker"; exit 1'
    run lib "$defs"$'\n''in_docker_group alice'
    [ "$status" -ne 0 ]
}
