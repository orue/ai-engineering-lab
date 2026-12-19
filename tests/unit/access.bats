#!/usr/bin/env bats
# Where ports are published and what passwords a new install gets.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# profile [key=value]... — a home server on a private network unless told otherwise.
profile() {
    local file="$HOME/.config/ai-engineering-lab/server-profile" kv
    mkdir -p "$(dirname "$file")"
    printf '%s\n' format=1 provider=bare-metal public_ipv4= public_ipv6= private_ips=192.168.1.5 tailscale_ip= > "$file"
    for kv in "$@"; do
        sed -i "/^${kv%%=*}=/d" "$file"
        echo "$kv" >> "$file"
    done
}

@test "exposure: any VM or public IPv4 is public, a home server isn't" {
    profile
    run lib server_exposure
    assert_output lan
    profile public_ipv6=2001:db8::1
    run lib server_exposure
    assert_output lan
    profile public_ipv4=203.0.113.7
    run lib server_exposure
    assert_output public
    profile provider=aws private_ips=10.0.0.4
    run lib server_exposure
    assert_output public
    profile private_ips=
    run lib server_exposure
    assert_output public
}

@test "a new install on a public server publishes on loopback only, on both runtimes" {
    profile provider=hetzner public_ipv4=203.0.113.7
    run lib 'ensure_server_profile() { :; }; ensure_publish_address; publish_address'
    assert_success
    assert_output_contains 127.0.0.1

    local rt
    for rt in podman docker; do
        run lib 'act_as_runtime "$1"; for s in "${STACK_ORDER[@]}"; do stage_stack "$s"; done' "$rt"
        assert_success
    done
    run grep -rhE '^PublishPort=[0-9]+:[0-9]+$|^ +- "[0-9]+:[0-9]+"$' "$QUADLET_DIR" "$(compose_dir)"
    assert_output ""
    assert_file_contains "$QUADLET_DIR/ailab-postgres.container" 'PublishPort=127.0.0.1:5432:5432'
    assert_file_contains "$(compose_dir)/jupyter/compose.yaml" '- "127.0.0.1:8888:8888"'
    # Every web UI and API in the catalog, by name.
    local ui
    for ui in $(lib 'for s in "${STACK_ORDER[@]}"; do tr "," " " <<< "${STACK_WEB_UI[$s]:-}"; done'); do
        grep -q '^PublishPort=127\.0\.0\.1:' "$QUADLET_DIR/${ui%.service}.container" \
            || { echo "$ui isn't on loopback"; return 1; }
        ! grep -qE '^PublishPort=(0\.0\.0\.0:|[0-9]+:[0-9]+$)' "$QUADLET_DIR/${ui%.service}.container"
    done
    # A line that already had an address keeps it.
    assert_file_contains "$QUADLET_DIR/ailab-garage.container" 'PublishPort=127.0.0.1:3903:3903'
}

@test "a home server keeps publishing everywhere" {
    profile
    run lib 'ensure_server_profile() { :; }; ensure_publish_address; publish_address; stage_stack llm' 
    assert_output 0.0.0.0
    use_runtime podman
    lib 'stage_stack llm'
    assert_file_contains "$QUADLET_DIR/ailab-litellm.container" 'PublishPort=4000:4000'
}

@test "a server that already has stacks is left as it is" {
    profile public_ipv4=203.0.113.7
    podman_host
    run lib 'ensure_server_profile() { :; }; ensure_publish_address; echo "[$(publish_address)]"'
    assert_output '[]'
}

@test "several servers: the private address the server list names" {
    profile provider=aws private_ips=10.0.0.4
    write_conf 'DEPLOYMENT_MODE="multi"' 'THIS_SERVER="here"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 1' 'server here 10.0.0.4 me /repo' > "$HOME/.config/ai-engineering-lab/servers"
    run lib default_publish_address
    assert_output 10.0.0.4
}

@test "an unusable address stops the install instead of publishing everywhere" {
    use_runtime podman
    write_conf 'PUBLISH_ADDRESS="oops"'
    run lib 'stage_stack llm'
    assert_failure
    assert_output_contains "isn't an IPv4 address"
    [ ! -e "$QUADLET_DIR/ailab-litellm.container" ]
}

@test "network-access.sh refuses an address this server doesn't have" {
    profile provider=aws private_ips=10.0.0.4
    stub systemctl
    # A current profile, so the script doesn't scan again.
    echo "scanned_epoch=$(date +%s)" >> "$HOME/.config/ai-engineering-lab/server-profile"
    local defs='server_profile_status() { echo ok; }'
    cp -R "$REPO_ROOT/scripts" "$BATS_TEST_TMPDIR/scripts"
    echo "$defs" >> "$BATS_TEST_TMPDIR/scripts/lib-ai-engineering-lab.sh"
    run bash "$BATS_TEST_TMPDIR/scripts/network-access.sh" set 10.9.9.9
    assert_failure
    assert_output_contains "isn't an address of this server"
    run bash "$BATS_TEST_TMPDIR/scripts/network-access.sh" set 10.0.0.4
    assert_success
    assert_file_contains "$(conf_file)" 'PUBLISH_ADDRESS="10.0.0.4"'
}

@test "an example password is replaced only before the data exists" {
    use_runtime podman
    write_env 'POSTGRES_PASSWORD=changeme_postgres'
    fake_runtime podman "" '[ "$1 $2" != "volume inspect" ]'
    run lib 'ensure_real_secret POSTGRES_PASSWORD ailab-postgres-data'
    assert_success
    run grep -c changeme "$(env_file)"
    assert_output 0

    write_env 'GF_SECURITY_ADMIN_PASSWORD=changeme_grafana'
    fake_runtime podman
    run lib 'ensure_real_secret GF_SECURITY_ADMIN_PASSWORD ailab-pgadmin-data'
    assert_output_contains 'still the example password'
    assert_file_contains "$(env_file)" changeme_grafana
}

@test "a runtime switch changes no password" {
    use_runtime podman
    write_env 'POSTGRES_PASSWORD=changeme_postgres'
    fake_runtime podman "" '[ "$1 $2" != "volume inspect" ]'
    run lib 'AI_ENGINEERING_LAB_IN_SWITCH=1; ensure_real_secret POSTGRES_PASSWORD ailab-postgres-data'
    assert_file_contains "$(env_file)" changeme_postgres
}

@test "preparing pgAdmin removes CloudBeaver and keeps its volume" {
    podman_host
    write_env 'POSTGRES_PASSWORD=x'
    fake_runtime podman "" '[ "$1 $2" != "volume inspect" ]'
    touch "$QUADLET_DIR"/{ailab-cloudbeaver.container,ailab-cloudbeaver-data.volume}
    run lib 'prepare_pgadmin'
    assert_success
    assert_called "systemctl --user stop ailab-cloudbeaver.service"
    refute_called "volume rm"
    [ ! -e "$QUADLET_DIR/ailab-cloudbeaver.container" ]
    [ ! -e "$QUADLET_DIR/ailab-cloudbeaver-data.volume" ]
    assert_file_contains "$(env_file)" 'PGADMIN_DEFAULT_EMAIL=admin@example.com'
    assert_file_contains "$(env_file)" 'PGADMIN_DEFAULT_PASSWORD='

    run lib 'prepare_pgadmin'
    assert_success
    refute_output_contains "CloudBeaver"
}

@test "preparing pgAdmin replaces an old default email and keeps any other" {
    podman_host
    fake_runtime podman "" '[ "$1 $2" != "volume inspect" ]'
    write_env 'PGADMIN_DEFAULT_EMAIL=admin@homelab.local'
    run lib 'prepare_pgadmin'
    assert_success
    assert_file_contains "$(env_file)" 'PGADMIN_DEFAULT_EMAIL=admin@example.com'

    write_env 'PGADMIN_DEFAULT_EMAIL=me@example.org'
    run lib 'prepare_pgadmin'
    assert_success
    assert_file_contains "$(env_file)" 'PGADMIN_DEFAULT_EMAIL=me@example.org'
}
