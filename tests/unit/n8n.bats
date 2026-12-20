#!/usr/bin/env bats
# n8n's settings file, n8n.env, written from .env by write_n8n_env
# (scripts/stacks/n8n.sh) whenever the stack's config files are copied.
#
# cspell:words postgresdb
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    rootless_docker_host
    OUT="$(compose_dir)/n8n"
    export OUT
    mkdir -p "$OUT"
}

@test "n8n.env stays empty before the installer sets n8n up" {
    run lib 'copy_stack_config_files n8n'
    assert_success
    [ ! -s "$OUT/n8n.env" ]
}

@test "n8n.env has the database, the key and the URL from .env" {
    cat >> "$(env_file)" <<'ENV'
N8N_DB_PASSWORD=dbpass
N8N_ENCRYPTION_KEY=test-key
N8N_URL=http://lab.example:5678
N8N_TIMEZONE=Europe/Madrid
ENV
    # PostgreSQL is on the shared network, so n8n reaches it by name.
    fake_runtime docker "" 'case "$*" in "container inspect"*) echo "ailab-net " ;; esac'
    run lib 'copy_stack_config_files n8n'
    assert_success
    local f="$OUT/n8n.env"
    assert_file_contains "$f" "DB_TYPE=postgresdb"
    assert_file_contains "$f" "DB_POSTGRESDB_HOST=ailab-postgres"
    assert_file_contains "$f" "DB_POSTGRESDB_PORT=5432"
    assert_file_contains "$f" "DB_POSTGRESDB_DATABASE=n8n"
    assert_file_contains "$f" "DB_POSTGRESDB_USER=n8n"
    assert_file_contains "$f" "DB_POSTGRESDB_PASSWORD=dbpass"
    assert_file_contains "$f" "N8N_ENCRYPTION_KEY=test-key"
    assert_file_contains "$f" "N8N_EDITOR_BASE_URL=http://lab.example:5678"
    assert_file_contains "$f" "N8N_WEBHOOK_URL=http://lab.example:5678/"
    assert_file_contains "$f" "GENERIC_TIMEZONE=Europe/Madrid"
    [ "$(stat -c %a "$f")" = 600 ]
}
