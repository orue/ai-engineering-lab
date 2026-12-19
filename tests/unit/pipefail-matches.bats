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
    # Shell builtins only (the test PATH has no `yes`). Without a status the
    # stub ends with the writer, so a closed pipe kills it (141), as it would
    # a real command.
    stub "$1" "echo '$2'; for _ in 1 2 3 4 5 6 7 8 9 10; do printf '%100000s\\n' x; done${3:+; exit $3}"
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

# The library's own checks. gpu_ready is run with the Docker branch forced and
# `engine` pointed at a stub.
gpu_ready_docker() {
    lib 'gpu_present() { return 0; }; is_docker() { return 0; }; engine() { engine_stub "$@"; }; gpu_ready'
}

@test "gpu_ready: sees nvidia on the first line of a large output" {
    big_output engine_stub '{"nvidia":{},"runc":{}}'
    run gpu_ready_docker
    [ "$status" -eq 0 ]
}

@test "gpu_ready: false without the nvidia runtime" {
    stub engine_stub 'echo "{\"runc\":{}}"'
    run gpu_ready_docker
    [ "$status" -ne 0 ]
}

@test "gpu_ready: false when engine fails, even if it printed the match" {
    stub engine_stub 'echo "{\"nvidia\":{}}"; exit 1'
    run gpu_ready_docker
    [ "$status" -ne 0 ]
}

@test "installed_packages: lists a package whose status is on the first line of a large output" {
    big_output dpkg-query "install ok installed"
    run lib 'installed_packages docker-ce'
    [ "$status" -eq 0 ]
    [ "$output" = "docker-ce" ]
}

@test "installed_packages: skips removed packages and failing dpkg-query" {
    stub dpkg-query 'echo "deinstall ok config-files"'
    run lib 'installed_packages docker-ce'
    [ -z "$output" ]
    stub dpkg-query 'echo "install ok installed"; exit 1'
    run lib 'installed_packages docker-ce'
    [ -z "$output" ]
}

@test "podman_docker_shim: sees the package in a large dpkg-query output" {
    stub docker 'echo "Docker version 27"'
    big_output dpkg-query "install ok installed"
    run lib 'podman_docker_shim'
    [ "$status" -eq 0 ]
    [[ "$output" == *"podman-docker package is installed"* ]]
}

@test "podman_docker_shim: not for a package that isn't installed" {
    stub docker 'echo "Docker version 27"'
    stub dpkg-query 'echo "deinstall ok config-files"'
    run lib 'podman_docker_shim'
    [ "$status" -ne 0 ]
}

@test "service_to_stack: finds a service, not an absent one or a mere prefix" {
    run lib 'STACK_ORDER=(alpha beta); declare -A STACK_SERVICES=([alpha]="ailab-a.service,ailab-ab.service" [beta]="ailab-b.service")
        service_to_stack ailab-ab.service; service_to_stack ailab-b.service; service_to_stack ailab-a; service_to_stack ailab-c.service; service_to_stack ailab-a-service'
    [ "$status" -eq 0 ]
    [ "$output" = $'alpha\nbeta' ]
}
