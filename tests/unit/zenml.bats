#!/usr/bin/env bats
# The zenml stack file: where it sits in the lab, and zenml.env, written from
# .env by write_zenml_env (scripts/stacks/zenml.sh).
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    rootless_docker_host
    OUT="$(compose_dir)/zenml"
    export OUT
    mkdir -p "$OUT"
}

@test "zenml is installable, after object storage, amd64 only, and called across servers" {
    run lib 'echo "order: ${STACK_ORDER[*]}"
        printf "call: %s\n" "${CROSS_CALLS[@]}"
        echo "deps: ${STACK_DEPENDS[zenml]}"
        echo "arch: ${STACK_ARCH[zenml]}"'
    assert_success
    [[ "$output" == *"order: "*"object-storage "*"zenml "*"dashboard "* ]] || _fail "order: $output"
    assert_output_contains "call: zenml object-storage 3900"
    assert_output_contains "call: jupyter zenml 8237"
    # The ZenML server supports MySQL and SQLite only: no PostgreSQL.
    assert_output_contains "deps: object-storage"
    assert_output_contains "arch: amd64"
}

@test "zenml.env stays empty before the installer sets ZenML up" {
    run lib 'copy_stack_config_files zenml'
    assert_success
    [ ! -s "$OUT/zenml.env" ]
}

@test "zenml.env has the admin account and the keys from .env, kept private" {
    cat >> "$(env_file)" <<'ENV'
ZENML_ADMIN_USER=boss
ZENML_ADMIN_PASSWORD=admin-pass
ZENML_SECRETS_KEY=secrets-key
ZENML_JWT_SECRET=jwt-key
ENV
    run lib 'copy_stack_config_files zenml'
    assert_success
    local f="$OUT/zenml.env"
    assert_equal "$(stat -c %a "$f")" 600
    assert_file_contains "$f" "ZENML_SERVER_AUTO_ACTIVATE=1"
    assert_file_contains "$f" "ZENML_DEFAULT_USER_NAME=boss"
    assert_file_contains "$f" "ZENML_DEFAULT_USER_PASSWORD=admin-pass"
    assert_file_contains "$f" "ZENML_SECRETS_STORE_TYPE=sql"
    assert_file_contains "$f" "ZENML_SECRETS_STORE_ENCRYPTION_KEY=secrets-key"
    assert_file_contains "$f" "ZENML_SERVER_JWT_SECRET_KEY=jwt-key"
}

@test "the admin user defaults to admin" {
    echo "ZENML_SECRETS_KEY=k" >> "$(env_file)"
    run lib 'write_zenml_env "$OUT"'
    assert_success
    assert_file_contains "$OUT/zenml.env" "ZENML_DEFAULT_USER_NAME=admin"
}
