#!/usr/bin/env bats
# The metabase stack file: where it sits in the lab, and metabase.env.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

@test "metabase is installable, after postgres, and calls it across servers" {
    run lib 'echo "order: ${STACK_ORDER[*]}"
        printf "call: %s\n" "${CROSS_CALLS[@]}"
        echo "deps: ${STACK_DEPENDS[metabase]}"'
    assert_success
    [[ "$output" == *"order: postgres "*" metabase "*" dashboard "* ]] || _fail "order: $output"
    assert_output_contains "call: metabase postgres 5432"
    assert_output_contains "deps: postgres"
}

@test "metabase.env is made from .env, kept private, and empty before setup" {
    run lib 'load_config() { :; }
        lab_endpoint() { echo "pg:5433"; }
        d=$(mktemp -d)
        write_metabase_env "$d"; [ ! -s "$d/metabase.env" ] && echo empty-before-setup
        mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")"
        printf "%s\n" METABASE_DB_PASSWORD=dbpw METABASE_ENCRYPTION_KEY=ek \
            METABASE_SESSION_KEY=sk > "$AI_ENGINEERING_LAB_ENV_FILE"
        write_metabase_env "$d"
        stat -c %a "$d/metabase.env"
        cat "$d/metabase.env"'
    assert_success
    assert_output_contains "empty-before-setup"
    assert_output_contains "600"
    assert_output_contains "MB_DB_TYPE=postgres"
    assert_output_contains "MB_DB_HOST=pg"
    assert_output_contains "MB_DB_PORT=5433"
    assert_output_contains "MB_DB_DBNAME=metabase"
    assert_output_contains "MB_DB_USER=metabase"
    assert_output_contains "MB_DB_PASS=dbpw"
    assert_output_contains "MB_ENCRYPTION_SECRET_KEY=ek"
    assert_output_contains "MB_SESSION_SECRET_KEY=sk"
}
