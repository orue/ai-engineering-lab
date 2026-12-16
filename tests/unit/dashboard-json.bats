#!/usr/bin/env bats
# The dashboard's data contract: status.json and servers.json. The runtime is
# faked; what the helper container would write into the volume is kept in a
# folder instead. docs/stacks/dashboard.md describes the fields.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() {
    sandbox_setup
    export VOLUME="$BATS_TEST_TMPDIR/volume"
    mkdir -p "$VOLUME"
    export AI_ENGINEERING_LAB_HOST_RAM_MB=16000
    stub hostname 'echo box'
}

# A Podman host with PostgreSQL running and the dashboard volume present.
# volume_write_file's last two arguments are the file name and the write mode.
dashboard_host() {
    use_runtime podman
    fake_runtime podman "" 'if [ "$1" = run ]; then n=$#; f="${!n:-${@:n-1:1}}"; mkdir -p "$(dirname "$VOLUME/$f")"; cat > "$VOLUME/$f"; fi'
    stub systemctl 'case "$*" in *"show -p"*) printf "Id=ailab-postgres.service\nLoadState=loaded\nActiveState=active\n\n" ;; esac'
}

write_profile() {  # write_profile <file> <key=value>...
    local file="$1"; shift
    mkdir -p "$(dirname "$file")"
    printf '%s\n' format=1 "$@" > "$file"
}

own_profile() { echo "$HOME/.config/ai-engineering-lab/server-profile"; }
other_profile() { echo "$HOME/.config/ai-engineering-lab/server-profiles/$1"; }

two_servers() {
    write_conf 'DEPLOYMENT_MODE="multi"' 'THIS_SERVER="alpha"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 4' \
        'server alpha 10.0.0.1 deploy /home/deploy/lab' \
        'server beta 10.0.0.2 deploy /home/deploy/lab' \
        'stack postgres alpha' 'stack llm beta' \
        > "$HOME/.config/ai-engineering-lab/servers"
}

@test "status.json has the schema, this server and the stack states" {
    dashboard_host
    run lib 'write_dashboard_status'
    assert_success
    json_valid < "$VOLUME/status.json"
    assert_file_contains "$VOLUME/status.json" '{"schema":1,'
    assert_file_contains "$VOLUME/status.json" "\"lab_version\":\"$(cat "$REPO_ROOT/VERSION")\""
    assert_file_contains "$VOLUME/status.json" '"this_server":"box"'
    assert_file_contains "$VOLUME/status.json" '"backup":null'
    assert_file_contains "$VOLUME/status.json" '"postgres":{"state":'
}

@test "status.json reports the last backup without its destination" {
    dashboard_host
    run lib '
        backup_status_set result ok
        backup_status_set last_run 1700000100
        backup_status_set last_ok 1700000100
        backup_status_set note "copied to me@nas:/backups"
        write_dashboard_status'
    assert_success
    json_valid < "$VOLUME/status.json"
    assert_file_contains "$VOLUME/status.json" '"backup":{"result":"ok","last_run":1700000100,"last_ok":1700000100}'
    run grep -c 'nas' "$VOLUME/status.json"
    assert_output 0
}

@test "servers.json on a single server lists this one, with no address" {
    dashboard_host
    run lib 'write_dashboard_status'
    assert_success
    json_valid < "$VOLUME/servers.json"
    assert_file_contains "$VOLUME/servers.json" '{"schema":1,'
    assert_file_contains "$VOLUME/servers.json" '"mode":"single","this_server":"box"'
    assert_file_contains "$VOLUME/servers.json" '{"name":"box","address":null,"placed":[],"profile":null}'
}

@test "servers.json lists every server with its placed stacks and scan" {
    dashboard_host
    two_servers
    write_profile "$(own_profile)" cpus=8 ram_total_mb=32000 os_id=ubuntu gpu=none gpu_model=
    write_profile "$(other_profile beta)" cpus=unknown 'cpu_model=Fast "9"'
    run lib 'write_dashboard_status'
    assert_success
    json_valid < "$VOLUME/servers.json"
    local json
    json=$(cat "$VOLUME/servers.json")
    [[ "$json" == *'"mode":"multi","this_server":"alpha","registry_serial":4'* ]]
    [[ "$json" == *'"name":"alpha","address":"10.0.0.1","placed":["postgres"]'* ]]
    [[ "$json" == *'"name":"beta","address":"10.0.0.2","placed":["llm"]'* ]]
    [[ "$json" == *'"os_id":"ubuntu"'* ]]
    [[ "$json" == *'"gpu_model":null'* ]]
    [[ "$json" == *'"cpus":8,"ram_total_mb":32000'* ]]
    [[ "$json" == *'"cpu_model":"Fast \"9\""'* ]]
    [[ "$json" == *'"cpus":null'* ]]
}

@test "servers.json leaves out what a page with no login shouldn't show" {
    dashboard_host
    two_servers
    write_profile "$(own_profile)" public_ipv4=203.0.113.7 ufw=inactive \
        ports_listening=22,5432 provider=acme
    run lib 'write_dashboard_status'
    assert_success
    local secret
    for secret in deploy /home/deploy 203.0.113.7 ufw ports_listening acme; do
        ! grep -qF -- "$secret" "$VOLUME/servers.json" || _fail "servers.json contains $secret"
    done
}

@test "a profile from another format is ignored" {
    dashboard_host
    mkdir -p "$(dirname "$(own_profile)")"
    printf '%s\n' format=99 cpus=8 > "$(own_profile)"
    run lib 'write_dashboard_status'
    assert_success
    assert_file_contains "$VOLUME/servers.json" '"profile":null'
}

@test "no dashboard volume: nothing is written" {
    use_runtime podman
    fake_runtime podman "" 'case "$1 $2" in "volume inspect") exit 1 ;; esac'
    stub systemctl
    run lib 'write_dashboard_status'
    assert_success
    refute_called "podman run"
}

report() {  # report [extra line...]
    printf '%s\n' 'schema 1' 'updated 2026-01-31T12:00:00Z' 'lab_version 0.3.0' 'runtime docker' \
        'host_ram_mb 8000' 'stack monitoring-agent running' 'service ailab-alloy.service running' \
        'installed_ram_mb 500' "$@"
}

@test "a server without the dashboard sends its report to the one that has it" {
    dashboard_host
    two_servers
    sed -i 's/^stack llm beta$/stack dashboard beta/' "$HOME/.config/ai-engineering-lab/servers"
    stub ssh 'cat > "$VOLUME/sent"'
    run lib 'write_dashboard_status'
    assert_success
    assert_called "sync-servers.sh --receive-status alpha"
    assert_file_contains "$VOLUME/sent" 'stack postgres partial'
    [ ! -e "$VOLUME/status.json" ]
}

@test "a received report becomes that server's status file" {
    dashboard_host
    two_servers
    report > "$BATS_TEST_TMPDIR/in"
    run lib 'receive_dashboard_status beta < "$1"' "$BATS_TEST_TMPDIR/in"
    assert_success
    json_valid < "$VOLUME/status/beta.json"
    assert_file_contains "$VOLUME/status/beta.json" '"this_server":"beta"'
    assert_file_contains "$VOLUME/status/beta.json" '"monitoring-agent":{"state":"running"'
}

@test "a report with anything unexpected is rejected whole" {
    dashboard_host
    two_servers
    local bad
    for bad in 'stack x" running' 'stack llm exploded' 'runtime bash' 'host_ram_mb -1' \
        'service ../etc.service running' 'surprise 1' 'updated 2026-01-31T12:00:00Z extra words here'; do
        report "$bad" > "$BATS_TEST_TMPDIR/in"
        run lib 'dashboard_status_json beta < "$1"' "$BATS_TEST_TMPDIR/in"
        assert_failure
        assert_output ""
    done
}

@test "a report from a server that isn't in the list is refused" {
    dashboard_host
    two_servers
    report > "$BATS_TEST_TMPDIR/in"
    run lib 'receive_dashboard_status gamma < "$1"' "$BATS_TEST_TMPDIR/in"
    assert_failure
    refute_called "podman run"
}

timer_file() { echo "$HOME/.config/systemd/user/ai-engineering-lab-status.timer"; }

@test "the status timer is on where the dashboard is installed, and off again after" {
    dashboard_host
    mkdir -p "$QUADLET_DIR"
    cp "$REPO_ROOT"/quadlets/dashboard/* "$QUADLET_DIR/"
    stub systemctl 'case "$*" in *is-active*|*is-enabled*) [ -f "$QUADLET_DIR/ailab-dashboard.container" ] || exit 1 ;; esac'
    run lib 'sync_status_timer'
    assert_success
    assert_file_contains "$(timer_file)" 'OnUnitActiveSec=1min'
    assert_called "enable --now ai-engineering-lab-status.timer"
    rm -f "$QUADLET_DIR"/ailab-dashboard*
    run run_script status-timer.sh run
    assert_success
    [ ! -e "$(timer_file)" ]
}

@test "a server without the dashboard gets the timer once it's placed elsewhere" {
    dashboard_host
    two_servers
    sed -i 's/^stack llm beta$/stack dashboard beta/' "$HOME/.config/ai-engineering-lab/servers"
    run lib 'status_timer_wanted'
    assert_success
}
