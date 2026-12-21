#!/usr/bin/env bats
# Stack files (scripts/stacks/<stack>.sh): the loader puts each in STACK_ORDER
# or PLANNED_STACKS by its STACK_STATUS, runs its write_<stack>_env, and the
# catalog checks see it. Also ensure_pg_database, which stack installers share.
# Fixture stack files only: the repo's own are covered by catalog.bats.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    export AI_ENGINEERING_LAB_STACKS_DIR="$BATS_TEST_TMPDIR/stacks"
    mkdir -p "$AI_ENGINEERING_LAB_STACKS_DIR"
}

# stack_file <stack> <status> <phase> [extra lines] — a stack file with every
# catalog field.
stack_file() {
    local s="$1"
    cat > "$AI_ENGINEERING_LAB_STACKS_DIR/$s.sh" <<EOS
STACK_STATUS["$s"]=$2
STACK_NAMES["$s"]="Name of $s"
STACK_RAM_MB["$s"]=500
STACK_PHASE["$s"]="$3"
STACK_ROLE["$s"]=data
STACK_SKILLS["$s"]="testing"
STACK_CLOUD_EQUIV["$s"]="-"
STACK_DOCS_URL["$s"]="https://example.com/$s"
STACK_SUMMARY["$s"]="A test stack."
${4:-}
EOS
}

BUILT_IN="postgres object-storage llm jupyter langfuse pipelines dashboard monitoring monitoring-agent"

@test "no stack files: the built-in stacks only" {
    run lib 'echo "${STACK_ORDER[*]}|${PLANNED_STACKS[*]}|${#PLANNED_STACK_NAMES[@]}"'
    assert_success
    assert_output "$BUILT_IN||0"
}

@test "available stacks go before dashboard, by phase and then by name" {
    stack_file beta available 5-ai
    stack_file alpha available 5-ai
    stack_file zeta available 1-database
    run lib 'echo "${STACK_ORDER[*]}"'
    assert_success
    assert_output "postgres object-storage llm jupyter langfuse pipelines zeta alpha beta dashboard monitoring monitoring-agent"
}

@test "an available stack is placeable, in the catalog and resolvable" {
    stack_file my-app available 2-pipelines 'STACK_DEPENDS["my-app"]="postgres"'
    run lib 'echo "${PLACEABLE_STACKS[*]}"'
    assert_output "postgres object-storage llm jupyter langfuse pipelines my-app dashboard monitoring"
    run lib 'catalog_stacks | grep -x my-app; catalog_name my-app; stack_deps_resolved my-app | tr "\n" " "'
    assert_success
    assert_output "my-app
Name of my-app
postgres my-app "
    run catalog_missing_fields
    assert_output ""
}

@test "a planned stack is only in the catalog, with its name moved" {
    stack_file later planned 6-mlops
    run lib '
        [[ " ${STACK_ORDER[*]} " == *" later "* ]] && echo "in STACK_ORDER"
        [[ " ${PLACEABLE_STACKS[*]} " == *" later "* ]] && echo "placeable"
        [ -z "${STACK_NAMES[later]:-}" ] || echo "still in STACK_NAMES"
        echo "${PLANNED_STACKS[*]}|${PLANNED_STACK_NAMES[later]}|$(catalog_name later)"
        catalog_stacks | tail -n 1'
    assert_success
    assert_output "later|Name of later|Name of later
later"
}

@test "planned stacks are ordered by phase and then by name" {
    stack_file p2 planned 6-mlops
    stack_file p1 planned 6-mlops
    stack_file p0 planned 3-lakehouse
    run lib 'echo "${PLANNED_STACKS[*]}"'
    assert_output "p0 p1 p2"
}

@test "a stack file missing a catalog field fails the catalog check" {
    stack_file my-app available 5-ai
    sed -i '/STACK_SUMMARY/d' "$AI_ENGINEERING_LAB_STACKS_DIR/my-app.sh"
    run catalog_missing_fields
    assert_output "STACK_SUMMARY[my-app] is missing"
}

@test "a stack file without a valid status is ignored, with a message" {
    stack_file odd maybe 5-ai
    run lib 'echo "${STACK_ORDER[*]}|${PLANNED_STACKS[*]}"'
    assert_success
    assert_output_contains "STACK_STATUS[odd] must be available or planned"
    assert_output_contains "$BUILT_IN|"
    refute_output_contains " odd"
}

@test "a stack file named after a built-in stack is not loaded" {
    echo 'STACK_SUMMARY[postgres]="changed"' > "$AI_ENGINEERING_LAB_STACKS_DIR/postgres.sh"
    run lib 'echo "${STACK_SUMMARY[postgres]}"'
    assert_output_contains "postgres is a built-in stack"
    refute_output_contains "changed"
}

@test "a stack file adds requirements and cross-server calls" {
    stack_file my-app available 5-ai 'STACK_MIN_RAM_MB["my-app"]=256
CROSS_CALLS+=("my-app postgres 5432")'
    run lib 'echo "${STACK_MIN_RAM_MB[my-app]}"; printf "%s\n" "${CROSS_CALLS[@]}" | grep my-app'
    assert_success
    assert_output "256
my-app postgres 5432"
}

@test "write_<stack>_env runs when the stack's config files are copied" {
    rootless_docker_host
    stack_file my-app available 5-ai 'write_my_app_env() { echo "written to $1" > "$1/my-app.env"; }'
    local out
    out="$(compose_dir)/my-app"
    mkdir -p "$out"
    run lib 'copy_stack_config_files my-app'
    assert_success
    assert_file_contains "$out/my-app.env" "written to $out"
}

# ── ensure_pg_database ────────────────────────────────────────

# The PostgreSQL container: a role or database exists when its name is in
# $BATS_TEST_TMPDIR/roles or /databases.
fake_postgres() {
    rootless_docker_host
    : > "$BATS_TEST_TMPDIR/roles"
    : > "$BATS_TEST_TMPDIR/databases"
    local body
    body=$(cat <<'EOS'
dir=$(dirname "$STUB_LOG") sql="${*: -1}"
name=$(grep -oE "(rolname|datname)='[^']*'" <<< "$sql" | cut -d"'" -f2)
case "$sql" in
    *"FROM pg_roles"*) grep -qx "$name" "$dir/roles" && echo 1 ;;
    *"FROM pg_database"*) grep -qx "$name" "$dir/databases" && echo 1 ;;
esac
exit 0
EOS
)
    fake_runtime docker "" "$body"
}

@test "ensure_pg_database creates a missing role and database" {
    fake_postgres
    write_env "MY_DB_PASSWORD=secret"
    run lib 'ensure_pg_database my_app MY_DB_PASSWORD'
    assert_success
    assert_called "CREATE ROLE my_app WITH LOGIN PASSWORD 'secret'"
    assert_called "CREATE DATABASE my_app OWNER my_app"
    refute_called "ALTER ROLE"
}

@test "ensure_pg_database resets an existing role's password and keeps its database" {
    fake_postgres
    echo my_app > "$BATS_TEST_TMPDIR/roles"
    echo my_app > "$BATS_TEST_TMPDIR/databases"
    write_env "MY_DB_PASSWORD=it's"
    run lib 'ensure_pg_database my_app MY_DB_PASSWORD'
    assert_success
    assert_called "ALTER ROLE my_app WITH LOGIN PASSWORD 'it''s'"
    refute_called "CREATE"
}

@test "ensure_pg_database refuses a bad name or a missing password" {
    fake_postgres
    write_env "MY_DB_PASSWORD=secret"
    run lib 'ensure_pg_database "x; DROP TABLE y" MY_DB_PASSWORD'
    assert_failure
    assert_output_contains "isn't a valid database name"
    run lib 'ensure_pg_database my_app NOT_SET'
    assert_failure
    assert_output_contains "NOT_SET isn't set in .env"
    refute_called "psql"
}

@test "a failing query stops ensure_pg_database" {
    rootless_docker_host
    write_env "MY_DB_PASSWORD=secret"
    fake_runtime docker "" 'exit 1'
    run lib 'ensure_pg_database my_app MY_DB_PASSWORD'
    assert_failure
    refute_called "CREATE"
}
