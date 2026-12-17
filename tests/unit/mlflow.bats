#!/usr/bin/env bats
# The mlflow stack file: where it sits in the lab, and mlflow.env, written from
# .env by write_mlflow_env (scripts/stacks/mlflow.sh).
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    podman_host
    mkdir -p "$QUADLET_DIR"
}

@test "mlflow is installable, built here, after its dependencies, and calls them across servers" {
    run lib 'echo "order: ${STACK_ORDER[*]}"
        printf "call: %s\n" "${CROSS_CALLS[@]}"
        echo "deps: ${STACK_DEPENDS[mlflow]}"
        echo "build: ${STACK_BUILD[mlflow]} ${STACK_BASE_IMAGE[mlflow]}"'
    assert_success
    [[ "$output" == *"order: postgres object-storage "*"mlflow "*"dashboard "* ]] || _fail "order: $output"
    assert_output_contains "call: mlflow postgres 5432"
    assert_output_contains "call: mlflow object-storage 3900"
    assert_output_contains "call: jupyter mlflow 5000"
    assert_output_contains "call: pipelines mlflow 5000"
    assert_output_contains "deps: postgres,object-storage"
    assert_output_contains "build: build ghcr.io/mlflow/mlflow:"
}

@test "the image's base is the stack's base image" {
    run lib 'echo "${STACK_BASE_IMAGE[mlflow]}"'
    assert_success
    assert_equal "ARG BASE=$output" "$(grep '^ARG BASE=' "$REPO_ROOT/images/mlflow/Dockerfile")"
}

@test "mlflow.env stays empty before the installer sets MLflow up" {
    run lib 'copy_stack_config_files mlflow'
    assert_success
    [ ! -s "$QUADLET_DIR/mlflow.env" ]
}

@test "mlflow.env has the database, the bucket and the S3 key from .env, kept private" {
    cat >> "$QUADLET_DIR/.env" <<'ENV'
MLFLOW_DB_PASSWORD=dbpass
S3_ENDPOINT=http://ailab-garage:3900
S3_REGION=garage
S3_URL_STYLE=path
S3_ACCESS_KEY_ID=GKtest
S3_SECRET_ACCESS_KEY=secret
S3_BUCKET_MLFLOW=runs
ENV
    # PostgreSQL is on the shared network, so MLflow reaches it by name.
    fake_runtime podman "" 'case "$*" in "container inspect"*) echo "ailab-net " ;; esac'
    run lib 'copy_stack_config_files mlflow'
    assert_success
    local f="$QUADLET_DIR/mlflow.env"
    assert_equal "$(stat -c %a "$f")" 600
    assert_file_contains "$f" "MLFLOW_BACKEND_STORE_URI=postgresql://mlflow:dbpass@ailab-postgres:5432/mlflow"
    assert_file_contains "$f" "MLFLOW_ARTIFACTS_DESTINATION=s3://runs/"
    assert_file_contains "$f" "MLFLOW_S3_ENDPOINT_URL=http://ailab-garage:3900"
    assert_file_contains "$f" "MLFLOW_BOTO_CLIENT_ADDRESSING_STYLE=path"
    assert_file_contains "$f" "AWS_DEFAULT_REGION=garage"
    assert_file_contains "$f" "AWS_ACCESS_KEY_ID=GKtest"
    assert_file_contains "$f" "AWS_SECRET_ACCESS_KEY=secret"
}

@test "allowed hosts keep MLflow's defaults and add the container, this server and MLFLOW_ALLOWED_HOSTS" {
    cat >> "$QUADLET_DIR/.env" <<'ENV'
MLFLOW_DB_PASSWORD=dbpass
S3_URL_STYLE=vhost
MLFLOW_ALLOWED_HOSTS=lab.example.com:*,100.64.*
ENV
    run lib 'lab_endpoint() { echo "pg:5432"; }
        hostname() { case "$1" in -s) echo workbench ;; -f) echo workbench.home.arpa ;; esac; }
        write_mlflow_env "$QUADLET_DIR"
        grep "^MLFLOW_BOTO_CLIENT_ADDRESSING_STYLE=" "$QUADLET_DIR/mlflow.env"
        sed -n "s/^MLFLOW_SERVER_ALLOWED_HOSTS=//p" "$QUADLET_DIR/mlflow.env" | tr , "\n"'
    assert_success
    assert_output_contains "MLFLOW_BOTO_CLIENT_ADDRESSING_STYLE=virtual"
    local h
    for h in localhost 'localhost:*' '127.0.0.1:*' 'ailab-mlflow:*' '192.168.*' '10.*' '172.1[6-9].*' \
        workbench 'workbench:*' 'workbench.local:*' 'workbench.home.arpa:*' 'lab.example.com:*' '100.64.*'; do
        [[ $'\n'"$output"$'\n' == *$'\n'"$h"$'\n'* ]] || _fail "missing $h in: $output"
    done
    [[ "$output" != *"workbench.home.arpa.local"* ]] || _fail "a full name got .local: $output"
}
