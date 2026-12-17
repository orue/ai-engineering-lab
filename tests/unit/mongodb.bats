#!/usr/bin/env bats
# MongoDB's settings file, mongodb.env, written from .env by write_mongodb_env,
# and the CPU check, mongodb_cpu_ok (scripts/stacks/mongodb.sh).
#
# cspell:words INITDB
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    podman_host
    mkdir -p "$QUADLET_DIR"
}

@test "mongodb.env stays empty before the installer sets MongoDB up" {
    run lib 'copy_stack_config_files mongodb'
    assert_success
    [ ! -s "$QUADLET_DIR/mongodb.env" ]
}

@test "mongodb.env has the root user and password from .env, and only those" {
    cat >> "$QUADLET_DIR/.env" <<'ENV'
MONGO_INITDB_ROOT_USERNAME=root
MONGO_INITDB_ROOT_PASSWORD=s3cret
POSTGRES_PASSWORD=other
ENV
    run lib 'copy_stack_config_files mongodb'
    assert_success
    local f="$QUADLET_DIR/mongodb.env"
    assert_file_contains "$f" "MONGO_INITDB_ROOT_USERNAME=root"
    assert_file_contains "$f" "MONGO_INITDB_ROOT_PASSWORD=s3cret"
    ! grep -q POSTGRES "$f"
    [ "$(stat -c %a "$f")" = 600 ]
}

@test "the user defaults to admin" {
    echo "MONGO_INITDB_ROOT_PASSWORD=s3cret" >> "$QUADLET_DIR/.env"
    run lib 'copy_stack_config_files mongodb'
    assert_success
    assert_file_contains "$QUADLET_DIR/mongodb.env" "MONGO_INITDB_ROOT_USERNAME=admin"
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
    cpu aarch64 $'Features\t: fp asimd evtstrm crc32 cpuid'
    run lib 'mongodb_cpu_ok'
    assert_failure
    assert_output_contains "ARMv8.2-A"
}

@test "a newer ARM CPU can" {
    cpu aarch64 $'Features\t: fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp asimddp'
    run lib 'mongodb_cpu_ok'
    assert_success
}

@test "a CPU it can't read is let through" {
    stub uname "echo x86_64"
    export AI_ENGINEERING_LAB_SCAN_ROOT="$BATS_TEST_TMPDIR/nothing"
    run lib 'mongodb_cpu_ok'
    assert_success
}
