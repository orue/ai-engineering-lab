#!/usr/bin/env bats
# The streaming stack's settings files, kafka.env and kafka-ui.env, written
# from .env by write_streaming_env (scripts/stacks/streaming.sh) whenever the
# stack's config files are copied; and the address Kafka advertises.
#
# cspell:words uipass
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    podman_host
    mkdir -p "$QUADLET_DIR"
    # No hostname -I on the test machine: the address comes from settings.
    stub hostname 'echo 192.168.1.50 10.88.0.1'
}

@test "kafka.env and kafka-ui.env stay empty before the installer sets streaming up" {
    run lib 'copy_stack_config_files streaming'
    assert_success
    [ ! -s "$QUADLET_DIR/kafka.env" ]
    [ ! -s "$QUADLET_DIR/kafka-ui.env" ]
}

@test "Kafka UI gets the login from .env, kept private" {
    write_env KAFKA_UI_PASSWORD=uipass
    run lib 'copy_stack_config_files streaming'
    assert_success
    local f="$QUADLET_DIR/kafka-ui.env"
    assert_file_contains "$f" "AUTH_TYPE=LOGIN_FORM"
    assert_file_contains "$f" "SPRING_SECURITY_USER_NAME=admin"
    assert_file_contains "$f" "SPRING_SECURITY_USER_PASSWORD=uipass"
    [ "$(stat -c %a "$f")" = 600 ]
    [ "$(stat -c %a "$QUADLET_DIR/kafka.env")" = 600 ]
}

@test "containers get Kafka by name; others at this server's first address" {
    write_env KAFKA_UI_PASSWORD=uipass
    run lib 'copy_stack_config_files streaming'
    assert_success
    assert_file_contains "$QUADLET_DIR/kafka.env" \
        "KAFKA_ADVERTISED_LISTENERS=INTERNAL://ailab-kafka:29092,EXTERNAL://192.168.1.50:9092"
}

@test "ports published on one address: Kafka advertises that one" {
    write_env KAFKA_UI_PASSWORD=uipass
    write_conf 'PUBLISH_ADDRESS="127.0.0.1"'
    run lib 'streaming_advertised_host'
    assert_success
    assert_output 127.0.0.1
}

@test "KAFKA_ADVERTISED_HOST in .env wins" {
    write_env KAFKA_UI_PASSWORD=uipass KAFKA_ADVERTISED_HOST=lab.home.arpa
    write_conf 'PUBLISH_ADDRESS="10.0.0.4"'
    run lib 'copy_stack_config_files streaming'
    assert_success
    assert_file_contains "$QUADLET_DIR/kafka.env" "EXTERNAL://lab.home.arpa:9092"
}

@test "the advertised port is the one Kafka publishes" {
    assert_file_contains "$REPO_ROOT/quadlets/streaming/ailab-kafka.container" "PublishPort=9092:9092"
    assert_file_contains "$REPO_ROOT/compose/streaming/compose.yaml" '- "9092:9092"'
}

@test "PostgreSQL runs with wal_level=logical in both definitions" {
    assert_file_contains "$REPO_ROOT/quadlets/postgres/ailab-postgres.container" "-c wal_level=logical"
    assert_file_contains "$REPO_ROOT/compose/postgres/compose.yaml" "-c wal_level=logical"
}

@test "the slot WAL cap is 10GB unless .env sets another" {
    run lib 'streaming_slot_wal_cap'
    assert_success
    assert_output 10GB
    write_env POSTGRES_MAX_SLOT_WAL_KEEP_SIZE=512MB
    run lib 'streaming_slot_wal_cap'
    assert_success
    assert_output 512MB
}

@test "the slot WAL cap can be turned off with -1" {
    write_env POSTGRES_MAX_SLOT_WAL_KEEP_SIZE=-1
    run lib 'streaming_slot_wal_cap'
    assert_success
    assert_output -1
}

@test "a slot WAL cap that isn't digits with MB or GB is refused" {
    local bad
    for bad in 10 10gb 10TB "10GB'; DROP TABLE x; --" " 10GB" -2 GB; do
        rm -f "$(env_file)"
        write_env "POSTGRES_MAX_SLOT_WAL_KEEP_SIZE=$bad"
        run lib 'streaming_slot_wal_cap'
        assert_failure
    done
}
