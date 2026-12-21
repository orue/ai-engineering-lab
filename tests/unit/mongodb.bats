#!/usr/bin/env bats
# MongoDB's settings file, mongodb.env, written from .env by write_mongodb_env,
# and the CPU check, mongodb_cpu_ok (scripts/stacks/mongodb.sh).
#
# cspell:words INITDB asimd
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    rootless_docker_host
    OUT="$(compose_dir)/mongodb"
    export OUT
    mkdir -p "$OUT"
}

@test "mongodb.env stays empty before the installer sets MongoDB up" {
    run lib 'copy_stack_config_files mongodb'
    assert_success
    [ ! -s "$OUT/mongodb.env" ]
}

@test "mongodb.env has the root user and password from .env, and only those" {
    cat >> "$(env_file)" <<'ENV'
MONGO_INITDB_ROOT_USERNAME=root
MONGO_INITDB_ROOT_PASSWORD=pw123
POSTGRES_PASSWORD=other
ENV
    run lib 'copy_stack_config_files mongodb'
    assert_success
    local f="$OUT/mongodb.env"
    assert_file_contains "$f" "MONGO_INITDB_ROOT_USERNAME=root"
    assert_file_contains "$f" "MONGO_INITDB_ROOT_PASSWORD=pw123"
    run grep -q POSTGRES "$f"
    assert_failure 1
    [ "$(stat -c %a "$f")" = 600 ]
}

@test "the user defaults to admin" {
    echo "MONGO_INITDB_ROOT_PASSWORD=pw123" >> "$(env_file)"
    run lib 'copy_stack_config_files mongodb'
    assert_success
    assert_file_contains "$OUT/mongodb.env" "MONGO_INITDB_ROOT_USERNAME=admin"
}

# cpu <machine> <cpuinfo line>: a scan root whose CPU has those flags.
cpu() {
    stub uname "echo $1"
    mkdir -p "$BATS_TEST_TMPDIR/root/proc"
    printf 'processor\t: 0\n%s\n' "$2" > "$BATS_TEST_TMPDIR/root/proc/cpuinfo"
    export AI_ENGINEERING_LAB_SCAN_ROOT="$BATS_TEST_TMPDIR/root"
}

@test "an x86_64 CPU with AVX can run MongoDB" {
    cpu x86_64 $'flags\t\t: fpu sse4_2 avx avx2'
    run lib 'mongodb_cpu_ok'
    assert_success
    assert_output ""
}

@test "an x86_64 CPU without AVX can't, and says why" {
    cpu x86_64 $'flags\t\t: fpu sse4_2 avx512_fake'
    run lib 'mongodb_cpu_ok'
    assert_failure
    assert_output_contains "no AVX"
}

@test "an ARMv8.0 CPU (Raspberry Pi 4) can't" {
    cpu aarch64 $'Features\t: fp asimd crc32'
    run lib 'mongodb_cpu_ok'
    assert_failure
    assert_output_contains "ARMv8.2-A"
}

@test "a newer ARM CPU can" {
    cpu aarch64 $'Features\t: fp asimd aes crc32 atomics'
    run lib 'mongodb_cpu_ok'
    assert_success
}

@test "a CPU it can't read is let through" {
    stub uname "echo x86_64"
    export AI_ENGINEERING_LAB_SCAN_ROOT="$BATS_TEST_TMPDIR/nothing"
    run lib 'mongodb_cpu_ok'
    assert_success
}
