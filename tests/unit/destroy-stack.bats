#!/usr/bin/env bats
# destroy_stack: removes one stack's services, containers, definitions,
# networks, volumes and images, and nothing else.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

compose_dir() { echo "$HOME/.config/ai-engineering-lab/compose"; }

# Every stack's quadlets and monitoring's config files, as the installers leave
# them, beside files the project doesn't own.
deploy_quadlets() {
    mkdir -p "$QUADLET_DIR"
    cp "$REPO_ROOT"/quadlets/*/* "$QUADLET_DIR/"
    cp "$REPO_ROOT"/configs/monitoring/{prometheus,grafana-datasource,grafana-dashboards}.yml "$QUADLET_DIR/"
    touch "$QUADLET_DIR"/{my-app.container,my-data.volume,my-grafana.container,prometheus.yml.old,notes.txt}
    write_env 'POSTGRES_PASSWORD=secret'
}

deploy_compose() {
    local stack dir
    for stack in postgresql dashboard caddy-proxy monitoring; do
        dir="$(compose_dir)/$stack"
        mkdir -p "$dir"
        cp "$REPO_ROOT/compose/$stack/compose.yaml" "$dir/"
        echo compose.yaml > "$dir/.compose-files"
    done
}

# Podman with every stack installed.
podman_host() {
    use_runtime podman
    stub systemctl
    deploy_quadlets
}

docker_host() {
    use_runtime docker
    stub systemctl
    deploy_compose
}

# Every file under HOME with a checksum, to show what changed.
snapshot() { find "$HOME" -type f -exec md5sum {} + | sort -k2; }
# The paths under a directory, relative to it.
tree() { find "$1" -mindepth 1 -printf '%P\n' | sort; }

destroy() { lib 'destroy_stack --no-confirm "$1"' "$1"; }

# Runtime bodies for fake_runtime.
# Nothing exists: listing works; inspecting or removing anything fails.
NOTHING_THERE='case "$*" in "ps "*|*" ls -q") exit 0 ;; *) exit 1 ;; esac'
# holding <command>... — those calls fail; everything else succeeds, so what
# they name still exists.
holding() {
    local cmd body='case "$*" in'
    for cmd in "$@"; do body+=" \"$cmd\") exit 1 ;;"; done
    echo "$body esac"
}

# ── Podman ────────────────────────────────────────────────────

@test "podman: monitoring is torn down in order, and nothing else is called" {
    podman_host
    run destroy monitoring
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "systemctl --user stop prometheus.service
systemctl --user disable prometheus.service
podman rm -f prometheus
systemctl --user stop grafana.service
systemctl --user disable grafana.service
podman rm -f grafana
systemctl --user stop node-exporter.service
systemctl --user disable node-exporter.service
podman rm -f node-exporter
systemctl --user stop podman-exporter.service
systemctl --user disable podman-exporter.service
podman rm -f podman-exporter
systemctl --user stop monitoring-network.service
podman network inspect monitoring
podman network rm monitoring
systemctl --user stop prometheus-data-volume.service
systemctl --user stop grafana-data-volume.service
systemctl --user daemon-reload
systemctl --user reset-failed
podman volume rm prometheus-data
podman volume rm grafana-data
podman rmi docker.io/prom/prometheus:v3.3.0
podman rmi docker.io/prom/node-exporter:v1.9.0
podman rmi quay.io/navidys/prometheus-podman-exporter:v1.14.1
podman rmi docker.io/grafana/grafana:11.6.0"
}

@test "podman: only the stack's quadlets and config files are deleted" {
    podman_host
    local before expected
    before=$(tree "$QUADLET_DIR")
    expected=$(grep -vxF -e prometheus.container -e grafana.container \
        -e node-exporter.container -e podman-exporter.container \
        -e prometheus-data.volume -e grafana-data.volume -e monitoring.network \
        -e prometheus.yml -e grafana-datasource.yml -e grafana-dashboards.yml <<< "$before")
    run destroy monitoring
    assert_success
    assert_equal "$(tree "$QUADLET_DIR")" "$expected"
}

@test "podman: destroying a stack without config files keeps monitoring's" {
    podman_host
    local before expected
    before=$(tree "$QUADLET_DIR")
    expected=$(grep -vxF -e postgresql.container -e pgadmin.container \
        -e postgresql.volume -e pgadmin.volume -e postgresql.network <<< "$before")
    run destroy postgresql
    assert_success
    assert_equal "$(tree "$QUADLET_DIR")" "$expected"
}

@test "podman: systemd reloads after the definitions are gone" {
    podman_host
    stub systemctl "if [ \"\$2\" = daemon-reload ]; then
    find '$QUADLET_DIR' -name '*.volume' -name 'grafana*' > '$BATS_TEST_TMPDIR/left'
fi"
    run destroy monitoring
    assert_success
    [ -f "$BATS_TEST_TMPDIR/left" ]
    assert_equal "$(cat "$BATS_TEST_TMPDIR/left")" ""
}

@test "podman: a volume's unit is named after its quadlet, not the volume" {
    podman_host
    run destroy dashboard
    assert_success
    assert_called "systemctl --user stop dashboard-volume.service"
    assert_called "podman volume rm dashboard-app"
}

@test "podman: QUADLET_DIR defaults to the user's systemd directory" {
    podman_host
    run lib 'unset QUADLET_DIR; destroy_stack --no-confirm dashboard'
    assert_success
    [ ! -e "$HOME/.config/containers/systemd/dashboard.container" ]
    [ -e "$HOME/.config/containers/systemd/postgresql.container" ]
}

@test "podman: a network that doesn't exist isn't removed" {
    podman_host
    fake_runtime podman "" '[ "$1 $2" != "network inspect" ]'
    run destroy dashboard
    assert_success
    refute_called "network rm"
    refute_output_contains "Removing network"
}

@test "podman: a stack that isn't installed is destroyed without error, twice" {
    use_runtime podman
    fake_runtime podman "" "$NOTHING_THERE"
    # systemctl fails for units it doesn't know; reload still works.
    stub systemctl '[ "$2" = daemon-reload ]'
    run destroy monitoring
    assert_success
    assert_output_contains "Monitoring (Prometheus + Grafana) destroyed."
    refute_output_contains "Couldn't"
    run destroy monitoring
    assert_success
}

@test "podman: destroying an installed stack twice succeeds" {
    podman_host
    run destroy monitoring
    assert_success
    local after
    after=$(snapshot)
    run destroy monitoring
    assert_success
    assert_equal "$(snapshot)" "$after"
}

# ── Docker ────────────────────────────────────────────────────

@test "docker: monitoring is torn down in order, and nothing else is called" {
    docker_host
    local dir
    dir="$(compose_dir)/monitoring"
    run destroy monitoring
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "docker compose -p monitoring --project-directory $dir -f $dir/compose.yaml down --remove-orphans
docker rm -f prometheus
docker rm -f grafana
docker rm -f node-exporter
docker rm -f cadvisor
docker network inspect monitoring
docker network rm monitoring
docker volume rm prometheus-data
docker volume rm grafana-data
docker rmi docker.io/prom/prometheus:v3.3.0
docker rmi docker.io/prom/node-exporter:v1.9.0
docker rmi gcr.io/cadvisor/cadvisor:v0.52.1
docker rmi docker.io/grafana/grafana:11.6.0"
}

@test "docker: only the stack's compose folder is deleted" {
    docker_host
    deploy_quadlets
    local before expected
    before=$(snapshot)
    expected=$(grep -vF "/compose/monitoring/" <<< "$before")
    run destroy monitoring
    assert_success
    [ ! -e "$(compose_dir)/monitoring" ]
    # Quadlet files and .env, the other runtime's included, are untouched.
    assert_equal "$(snapshot)" "$expected"
}

@test "docker: compose stops the project while its files still exist" {
    docker_host
    local file
    file="$(compose_dir)/monitoring/compose.yaml"
    fake_runtime docker "" "case \"\$*\" in *' down '*) [ -f '$file' ] && touch '$BATS_TEST_TMPDIR/had-file' ;; esac"
    run destroy monitoring
    assert_success
    [ -e "$BATS_TEST_TMPDIR/had-file" ]
}

@test "docker: compose gets every file listed for the project" {
    docker_host
    local dir
    dir="$(compose_dir)/dashboard"
    printf '%s\n' compose.yaml override.yaml > "$dir/.compose-files"
    run destroy dashboard
    assert_success
    assert_called "-f $dir/compose.yaml -f $dir/override.yaml down --remove-orphans"
}

@test "docker: without a compose folder, containers and volumes are still removed" {
    use_runtime docker
    run destroy dashboard
    assert_success
    refute_called "compose"
    assert_called "docker rm -f dashboard"
    assert_called "docker volume rm dashboard-app"
}

@test "docker: systemd is left alone" {
    docker_host
    run destroy monitoring
    assert_success
    refute_called "systemctl"
}

@test "docker: a stack that isn't installed is destroyed without error" {
    use_runtime docker
    fake_runtime docker "" "$NOTHING_THERE"
    run destroy monitoring
    assert_success
    assert_output_contains "Monitoring (Prometheus + Grafana) destroyed."
    refute_output_contains "Couldn't"
}

@test "docker: a failing runtime doesn't stop the teardown, and a rerun succeeds" {
    docker_host
    fake_runtime docker "" 'exit 1'
    run destroy monitoring
    assert_failure 2
    assert_called "docker rmi docker.io/grafana/grafana:11.6.0"
    refute_output_contains "Monitoring (Prometheus + Grafana) destroyed."
    local item
    for item in "container prometheus" "container cadvisor" "network monitoring" \
        "volume grafana-data" "image docker.io/grafana/grafana:11.6.0"; do
        assert_output_contains "Couldn't remove $item: Docker isn't answering"
    done
    [ -f "$(compose_dir)/monitoring/compose.yaml" ]

    fake_runtime docker
    run destroy monitoring
    assert_success
    [ ! -e "$(compose_dir)/monitoring" ]
}

# ── Both runtimes ─────────────────────────────────────────────

@test "each stack removes exactly its own containers, volumes and images" {
    local rt stack
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        for stack in postgresql dashboard caddy-proxy monitoring; do
            : > "$STUB_LOG"
            run destroy "$stack"
            assert_success
            assert_equal "$rt $stack: $(sed -n "s/^$rt rm -f //p" "$STUB_LOG")" \
                "$rt $stack: $(lib 'tr , "\n" <<< "${STACK_SERVICES[$1]}" | sed "s/\.service$//"' "$stack")"
            assert_equal "$rt $stack: $(sed -n "s/^$rt volume rm //p" "$STUB_LOG")" \
                "$rt $stack: $(lib 'tr , "\n" <<< "${STACK_VOLUMES[$1]}"' "$stack")"
            assert_equal "$rt $stack: $(sed -n "s/^$rt rmi //p" "$STUB_LOG")" \
                "$rt $stack: $(lib 'tr , "\n" <<< "${STACK_IMAGES[$1]}"' "$stack")"
            refute_called "prune"
            refute_called "reset --"
        done
    done
}

# dashboard and caddy-proxy share an image; without -f the runtime keeps it
# while the other stack's container uses it.
@test "images are never force-removed" {
    podman_host
    run destroy dashboard
    assert_success
    assert_called "podman rmi docker.io/library/caddy:2.11.2-alpine"
    refute_called "rmi -f"
    refute_called "rmi --force"
}

@test "the image removed is the version pinned on this server" {
    podman_host
    mkdir -p "$HOME/.config/ai-engineering-lab"
    echo "docker.io/library/postgres:17 docker.io/library/postgres:17.6" \
        > "$HOME/.config/ai-engineering-lab/image-pins"
    run destroy postgresql
    assert_success
    assert_called "podman rmi docker.io/library/postgres:17.6"
    assert_equal "$(grep -cxF 'podman rmi docker.io/library/postgres:17' "$STUB_LOG")" 0
}

@test "an empty, unknown or missing stack name fails and touches nothing" {
    local rt before
    stub systemctl
    deploy_quadlets
    deploy_compose
    for rt in podman docker; do
        rm -f "$(conf_file)"
        use_runtime "$rt"
        before=$(snapshot)
        run destroy ""
        assert_failure
        run destroy nope
        assert_failure
        run lib 'destroy_stack --no-confirm'
        assert_failure
        run lib 'destroy_stack'
        assert_failure
        assert_equal "$(snapshot)" "$before"
        assert_equal "$(cat "$STUB_LOG")" ""
    done
}

# ── Confirmation ──────────────────────────────────────────────

@test "the confirmation names the stack, its volumes and images" {
    podman_host
    run lib 'destroy_stack monitoring <<< n'
    assert_output_contains "Monitoring (Prometheus + Grafana)"
    assert_output_contains "prometheus-data grafana-data"
    assert_output_contains "docker.io/grafana/grafana:11.6.0"
}

@test "declining the confirmation changes nothing" {
    local rt answer before
    stub systemctl
    deploy_quadlets
    deploy_compose
    for rt in podman docker; do
        rm -f "$(conf_file)"
        use_runtime "$rt"
        before=$(snapshot)
        for answer in n N no "" maybe " "; do
            run lib 'destroy_stack monitoring <<< "$1"' "$answer"
            assert_failure 1
            assert_output_contains "Aborted."
            refute_output_contains "Destroying"
        done
        assert_equal "$(snapshot)" "$before"
        assert_equal "$(cat "$STUB_LOG")" ""
    done
}

@test "no input at all counts as declining" {
    podman_host
    local before
    before=$(snapshot)
    run lib 'destroy_stack monitoring < /dev/null'
    assert_failure 1
    assert_output_contains "Aborted."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "accepting the confirmation destroys the stack" {
    podman_host
    run lib 'destroy_stack monitoring <<< y'
    assert_success
    assert_called "podman volume rm grafana-data"
    [ ! -e "$QUADLET_DIR/grafana.container" ]
}

@test "--no-confirm asks nothing" {
    podman_host
    run destroy monitoring
    assert_success
    refute_output_contains "Permanently delete"
}

# ── Reporting ─────────────────────────────────────────────────

@test "a volume that can't be removed isn't reported as destroyed" {
    podman_host
    # The volume exists, but another container holds it.
    fake_runtime podman "" '[ "$1 $2 ${3:-}" != "volume rm grafana-data" ]'
    run destroy monitoring
    assert_failure 2
    refute_output_contains "Monitoring (Prometheus + Grafana) destroyed."
    assert_output_contains "Couldn't remove volume grafana-data (still in use?)"
    assert_output_contains "Monitoring (Prometheus + Grafana) was not fully destroyed."
    refute_output_contains "Couldn't remove volume prometheus-data"
}

@test "whatever is left is named, and the rest is still removed" {
    local rt item
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        for item in "container prometheus" "network monitoring" "volume prometheus-data" \
            "image docker.io/prom/prometheus:v3.3.0"; do
            : > "$STUB_LOG"
            case "$item" in
                container*) fake_runtime "$rt" "" "$(holding "rm -f ${item#* }")" ;;
                image*) fake_runtime "$rt" "" "$(holding "rmi ${item#* }")" ;;
                *) fake_runtime "$rt" "" "$(holding "${item% *} rm ${item#* }")" ;;
            esac
            run destroy monitoring
            assert_failure 2
            assert_output_contains "Couldn't remove $item (still in use?)"
            assert_equal "$rt $item: $(grep -c "Couldn't" <<< "$output")" "$rt $item: 1"
            refute_output_contains "Monitoring (Prometheus + Grafana) destroyed."
            assert_called "$rt volume rm grafana-data"
            assert_called "$rt rmi docker.io/grafana/grafana:11.6.0"
        done
    done
}

@test "podman: a runtime that isn't answering is reported, not taken as gone" {
    podman_host
    fake_runtime podman "" 'exit 1'
    run destroy postgresql
    assert_failure 2
    assert_output_contains "Couldn't remove container postgresql: Podman isn't answering"
    assert_output_contains "Couldn't remove network postgresql: Podman isn't answering"
    assert_output_contains "Couldn't remove volume pgadmin-data: Podman isn't answering"
    assert_output_contains "Couldn't remove image docker.io/library/postgres:17: Podman isn't answering"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
}

@test "podman: a service that can't be stopped is reported" {
    podman_host
    stub systemctl '[ "$2 $3" != "stop grafana.service" ]'
    run destroy monitoring
    assert_failure 2
    assert_output_contains "Couldn't stop service grafana.service"
    refute_output_contains "Monitoring (Prometheus + Grafana) destroyed."
}

@test "podman: a failed systemd reload is reported" {
    podman_host
    stub systemctl '[ "$2" != daemon-reload ]'
    run lib 'destroy_stack --no-confirm monitoring || exit $?'
    assert_failure 2
    assert_output_contains "systemd didn't reload"
    assert_called "podman volume rm grafana-data"
    refute_output_contains "Monitoring (Prometheus + Grafana) destroyed."
}

@test "podman: a definition that can't be deleted is reported" {
    podman_host
    local real
    real=$(PATH="${PATH#*:}" type -P rm)
    stub rm "case \"\$*\" in */grafana.container) exit 1 ;; esac; exec '$real' \"\$@\""
    run lib 'destroy_stack --no-confirm monitoring || exit $?'
    assert_failure 2
    assert_output_contains "Couldn't remove file $QUADLET_DIR/grafana.container"
    [ ! -e "$QUADLET_DIR/grafana.volume" ]
    [ ! -e "$QUADLET_DIR/prometheus.yml" ]
}

@test "docker: the compose folder stays while a container, network or volume is left" {
    docker_host
    local cmd
    for cmd in "rm -f grafana" "network rm monitoring" "volume rm grafana-data"; do
        fake_runtime docker "" "$(holding "$cmd")"
        run destroy monitoring
        assert_failure 2
        assert_output_contains "Kept $(compose_dir)/monitoring"
        [ -f "$(compose_dir)/monitoring/compose.yaml" ]
    done
}

@test "docker: an image left behind doesn't keep the compose folder" {
    docker_host
    fake_runtime docker "" "$(holding "rmi docker.io/grafana/grafana:11.6.0")"
    run destroy monitoring
    assert_failure 2
    [ ! -e "$(compose_dir)/monitoring" ]
}

# ── Shared images ─────────────────────────────────────────────

# A runtime that won't remove the caddy image because a container uses it.
# image_held_by <runtime> <name as inspect prints it>
image_held_by() {
    fake_runtime "$1" "" "case \"\$*\" in
    'rmi '*) exit 1 ;;
    'image inspect -f '*) echo sha256:caddy ;;
    'ps -aq') printf '%s\\n' c1 c2 ;;
    'container inspect -f '*' c1 c2') printf '%s\\n' 'sha256:other /unrelated' 'sha256:caddy $2' ;;
esac"
}

@test "an image another container uses is kept, and that's not a failure" {
    local rt name
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        # Docker prints a / before the name, Podman doesn't.
        name=caddy-proxy
        [ "$rt" = docker ] && name=/caddy-proxy
        image_held_by "$rt" "$name"
        run destroy dashboard
        assert_success
        assert_output_contains "Kept image docker.io/library/caddy:2.11.2-alpine (another container uses it)"
        assert_output_contains "$(lib 'echo "${STACK_NAMES[dashboard]}"') destroyed."
        refute_called "rmi -f"
        refute_called "rmi --force"
    done
}

@test "an image only the stack's own container still uses is reported" {
    local rt name
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        name=dashboard
        [ "$rt" = docker ] && name=/dashboard
        image_held_by "$rt" "$name"
        run destroy dashboard
        assert_failure 2
        assert_output_contains "Couldn't remove image docker.io/library/caddy:2.11.2-alpine"
        refute_output_contains "Kept image"
    done
}

# ── Callers ───────────────────────────────────────────────────

# Docker with every stack installed, where one volume can't be removed.
held_volume_host() {
    docker_host
    fake_runtime docker "" "$(holding "volume rm postgresql-data")"
}

@test "destroy.sh: destroying all goes on past a failure and ends in error" {
    held_volume_host
    # The last menu entry is "all"; then the confirmation and the typed YES.
    local all
    all=$(($(lib 'echo ${#STACK_ORDER[@]}') + 1))
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< "$all"$'\ny\nYES'
    assert_failure 1
    assert_called "docker volume rm grafana-data"
    assert_called "docker volume rm dashboard-app"
    assert_output_contains "Not fully destroyed:"
    assert_output_contains "Destroy incomplete"
    refute_output_contains "Destroy complete"
}

@test "destroy.sh: one stack that isn't fully destroyed ends in error" {
    held_volume_host
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_failure 1
    assert_output_contains "Destroy incomplete"
    refute_output_contains "Destroy complete"
}

@test "destroy.sh: a destroyed stack is reported complete" {
    docker_host
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_success
    assert_output_contains "Destroy complete"
}

@test "reset.sh: goes on past a failure and ends in error" {
    held_volume_host
    run run_script reset.sh --yes --keep-settings --keep-firewall
    assert_failure 1
    assert_called "docker volume rm grafana-data"
    assert_called "docker volume rm dashboard-app"
    assert_output_contains "What's left"
    assert_output_contains "Uninstall / reset incomplete"
    refute_output_contains "Uninstall / reset complete"
}

@test "reset.sh: a full reset that clears what was left succeeds" {
    podman_host
    local gone="$BATS_TEST_TMPDIR/reset-done"
    fake_runtime podman "" "case \"\$*\" in
    'system reset --force') touch '$gone' ;;
    'volume rm postgresql-data') [ -e '$gone' ] ;;
    'volume inspect postgresql-data') [ ! -e '$gone' ] ;;
esac"
    run run_script reset.sh --yes --full --keep-settings --keep-firewall
    assert_success
    assert_output_contains "Checking the stacks that weren't fully removed again"
    assert_output_contains "Uninstall / reset complete"
}

@test "reset.sh: a parked stack that can't be removed is kept for a rerun" {
    docker_host
    local parked="$HOME/.config/ai-engineering-lab/parked/podman"
    mkdir -p "$parked/postgresql" "$parked/dashboard"
    touch "$parked/postgresql/postgresql.container" "$parked/dashboard/dashboard.container"
    fake_runtime podman "" "$(holding "volume rm postgresql-data")"
    run run_script reset.sh --yes --keep-settings --keep-firewall
    assert_failure 1
    [ -e "$parked/postgresql/postgresql.container" ]
    [ ! -e "$parked/dashboard" ]
    # The active runtime's stacks are still removed.
    assert_called "docker volume rm grafana-data"
    assert_output_contains "Stacks on Podman (inactive)"
}
