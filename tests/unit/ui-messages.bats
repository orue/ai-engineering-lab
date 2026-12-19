#!/usr/bin/env bats
# ui_warning and ui_error write to stderr, so a script's stdout can be piped
# or captured without them and 2> catches them alone.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# Run a message function with stdout and stderr in separate files.
split() {
    lib "$1 'disk is full' >\"\$BATS_TEST_TMPDIR/out\" 2>\"\$BATS_TEST_TMPDIR/err\""
}

@test "ui_warning writes to stderr and nothing to stdout" {
    split ui_warning
    [ ! -s "$BATS_TEST_TMPDIR/out" ]
    [ "$(cat "$BATS_TEST_TMPDIR/err")" = "  ! disk is full" ]
}

@test "ui_error writes to stderr and nothing to stdout" {
    split ui_error
    [ ! -s "$BATS_TEST_TMPDIR/out" ]
    [ "$(cat "$BATS_TEST_TMPDIR/err")" = "  ✗ disk is full" ]
}

@test "no escape codes when stderr isn't a terminal, even with colors set" {
    run lib '
        RED=$(printf "\033[31m") YELLOW=$(printf "\033[33m") NC=$(printf "\033[0m")
        ui_warning "a" 2>"$BATS_TEST_TMPDIR/err"
        ui_error "b" 2>>"$BATS_TEST_TMPDIR/err"'
    [ "$status" -eq 0 ]
    [ "$(cat "$BATS_TEST_TMPDIR/err")" = "$(printf '  ! a\n  ✗ b')" ]
    [ -z "$(tr -d -c '\033' < "$BATS_TEST_TMPDIR/err")" ]
}

@test "both return 0 under set -euo pipefail" {
    run lib 'ui_warning "a" 2>/dev/null; ui_error "b" 2>/dev/null; echo reached'
    [ "$status" -eq 0 ]
    assert_output reached
}
