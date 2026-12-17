#!/usr/bin/env bats
# Forgejo's settings file, forgejo.env, written from .env by
# write_forgejo_env (scripts/stacks/forgejo.sh) whenever the stack's config
# files are copied.
#
# cspell:words forgejo PASSWD
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    podman_host
    mkdir -p "$QUADLET_DIR"
}

@test "forgejo.env stays empty before the installer sets Forgejo up" {
    run lib 'copy_stack_config_files forgejo'
    assert_success
    [ ! -s "$QUADLET_DIR/forgejo.env" ]
}

@test "forgejo.env has the database, the URL and sign-up off" {
    cat >> "$QUADLET_DIR/.env" <<'ENV'
FORGEJO_DB_PASSWORD=dbpass
FORGEJO_URL=http://lab.example:3003/
ENV
    # PostgreSQL is on the shared network, so Forgejo reaches it by name.
    fake_runtime podman "" 'case "$*" in "container inspect"*) echo "ailab-net " ;; esac'
    run lib 'copy_stack_config_files forgejo'
    assert_success
    local f="$QUADLET_DIR/forgejo.env"
    assert_file_contains "$f" "FORGEJO__database__DB_TYPE=postgres"
    assert_file_contains "$f" "FORGEJO__database__HOST=ailab-postgres:5432"
    assert_file_contains "$f" "FORGEJO__database__NAME=forgejo"
    assert_file_contains "$f" "FORGEJO__database__USER=forgejo"
    assert_file_contains "$f" "FORGEJO__database__PASSWD=dbpass"
    assert_file_contains "$f" "FORGEJO__server__ROOT_URL=http://lab.example:3003/"
    assert_file_contains "$f" "FORGEJO__server__DOMAIN=lab.example"
    assert_file_contains "$f" "FORGEJO__server__SSH_DOMAIN=lab.example"
    assert_file_contains "$f" "FORGEJO__server__SSH_PORT=2222"
    assert_file_contains "$f" "FORGEJO__service__DISABLE_REGISTRATION=true"
    assert_file_contains "$f" "FORGEJO__security__INSTALL_LOCK=true"
    [ "$(stat -c %a "$f")" = 600 ]
}
