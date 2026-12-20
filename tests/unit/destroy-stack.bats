#!/usr/bin/env bats
# destroy_stack: removes one stack's services, containers, definitions,
# networks, volumes and images, and nothing else.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

# Files in the quadlet dir that the project doesn't own.
add_own_files() {
    touch "$QUADLET_DIR"/{my-app.container,my-data.volume,my-grafana.container,prometheus.yml.old,notes.txt}
}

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

@test "podman: postgres is torn down in order, and nothing else is called" {
    podman_host
    run destroy postgres
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "systemctl --user stop ailab-postgres.service
systemctl --user disable ailab-postgres.service
podman rm -f ailab-postgres
systemctl --user stop ailab-pgadmin.service
systemctl --user disable ailab-pgadmin.service
podman rm -f ailab-pgadmin
systemctl --user stop ailab-postgres-network.service
podman network inspect ailab-postgres
podman network rm ailab-postgres
systemctl --user stop ailab-postgres-data-volume.service
systemctl --user stop ailab-pgadmin-data-volume.service
systemctl --user daemon-reload
systemctl --user reset-failed
podman volume rm ailab-postgres-data
podman volume rm ailab-pgadmin-data
podman rmi docker.io/pgvector/pgvector:0.8.7-pg17-trixie
podman rmi docker.io/dpage/pgadmin4:9.20"
}

@test "podman: only the stack's quadlets and config files are deleted" {
    podman_host
    add_own_files
    local before expected
    before=$(tree "$QUADLET_DIR")
    expected=$(grep -vxF -e ailab-postgres.container -e ailab-pgadmin.container \
        -e ailab-postgres-data.volume -e ailab-pgadmin-data.volume -e ailab-postgres.network <<< "$before")
    run destroy postgres
    assert_success
    assert_equal "$(tree "$QUADLET_DIR")" "$expected"
}

@test "podman: destroying a stack without config files keeps the LLM's" {
    podman_host
    add_own_files
    local before expected
    before=$(tree "$QUADLET_DIR")
    expected=$(grep -vxF -e ailab-postgres.container -e ailab-pgadmin.container \
        -e ailab-postgres-data.volume -e ailab-pgadmin-data.volume -e ailab-postgres.network <<< "$before")
    run destroy postgres
    assert_success
    assert_equal "$(tree "$QUADLET_DIR")" "$expected"
}

@test "podman: systemd reloads after the definitions are gone" {
    podman_host
    stub systemctl "if [ \"\$2\" = daemon-reload ]; then
    find '$QUADLET_DIR' -name '*.volume' -name 'ailab-pgadmin*' > '$BATS_TEST_TMPDIR/left'
fi"
    run destroy postgres
    assert_success
    [ -f "$BATS_TEST_TMPDIR/left" ]
    assert_equal "$(cat "$BATS_TEST_TMPDIR/left")" ""
}

@test "podman: a volume's unit is named after its quadlet, not the volume" {
    podman_host
    run destroy dashboard
    assert_success
    assert_called "systemctl --user stop ailab-dashboard-app-volume.service"
    assert_called "podman volume rm ailab-dashboard-app"
}

@test "podman: QUADLET_DIR defaults to the user's systemd directory" {
    podman_host
    run lib 'unset QUADLET_DIR; destroy_stack --no-confirm dashboard'
    assert_success
    [ ! -e "$HOME/.config/containers/systemd/ailab-dashboard.container" ]
    [ -e "$HOME/.config/containers/systemd/ailab-postgres.container" ]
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
    run destroy postgres
    assert_success
    assert_output_contains "PostgreSQL + pgAdmin destroyed."
    refute_output_contains "Couldn't"
    run destroy postgres
    assert_success
}

@test "podman: destroying an installed stack twice succeeds" {
    podman_host
    run destroy postgres
    assert_success
    local after
    after=$(snapshot)
    run destroy postgres
    assert_success
    assert_equal "$(snapshot)" "$after"
}

# ── Docker ────────────────────────────────────────────────────

@test "docker: postgres is torn down in order, and nothing else is called" {
    docker_host
    local dir
    dir="$(compose_dir)/postgres"
    run destroy postgres
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "docker compose -p postgres --project-directory $dir -f $dir/compose.yaml down --remove-orphans
docker rm -f ailab-postgres
docker rm -f ailab-pgadmin
docker network inspect ailab-postgres
docker network rm ailab-postgres
docker volume rm ailab-postgres-data
docker volume rm ailab-pgadmin-data
docker rmi docker.io/pgvector/pgvector:0.8.7-pg17-trixie
docker rmi docker.io/dpage/pgadmin4:9.20"
}

@test "docker: only the stack's compose folder is deleted" {
    docker_host
    deploy_quadlets
    local before expected
    before=$(snapshot)
    expected=$(grep -vF "/compose/postgres/" <<< "$before")
    run destroy postgres
    assert_success
    [ ! -e "$(compose_dir)/postgres" ]
    # Quadlet files and .env, the other runtime's included, are untouched.
    assert_equal "$(snapshot)" "$expected"
}

@test "docker: compose stops the project while its files still exist" {
    docker_host
    local file
    file="$(compose_dir)/postgres/compose.yaml"
    fake_runtime docker "" "case \"\$*\" in *' down '*) [ -f '$file' ] && touch '$BATS_TEST_TMPDIR/had-file' ;; esac"
    run destroy postgres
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
    assert_called "docker rm -f ailab-dashboard"
    assert_called "docker volume rm ailab-dashboard-app"
}

@test "docker: networks come from STACK_NETWORKS, even with no quadlets listed" {
    docker_host
    run lib 'STACK_QUADLETS[postgres]=""; destroy_stack --no-confirm postgres'
    assert_success
    assert_called "docker network rm ailab-postgres"
}

@test "docker: a stack's network list is what gets removed, nothing more" {
    docker_host
    run lib 'STACK_NETWORKS[postgres]="ailab-one,ailab-two"; destroy_stack --no-confirm postgres'
    assert_success
    assert_called "docker network rm ailab-one"
    assert_called "docker network rm ailab-two"
    refute_called "docker network rm ailab-postgres"
}

@test "docker: destroying a stack never removes the shared network" {
    docker_host
    local stack
    for stack in $(lib 'echo "${STACK_ORDER[@]}"'); do
        run lib 'STACK_QUADLETS[$1]=""; destroy_stack --no-confirm "$1"' "$stack"
        assert_success
    done
    ! grep -qxF "docker network rm ailab-net" "$STUB_LOG" || _fail "removed ailab-net" "$(cat "$STUB_LOG")"
}

@test "docker: systemd is left alone" {
    docker_host
    run destroy postgres
    assert_success
    refute_called "systemctl"
}

@test "docker: a stack that isn't installed is destroyed without error" {
    use_runtime docker
    fake_runtime docker "" "$NOTHING_THERE"
    run destroy postgres
    assert_success
    assert_output_contains "PostgreSQL + pgAdmin destroyed."
    refute_output_contains "Couldn't"
}

@test "docker: a failing runtime doesn't stop the teardown, and a rerun succeeds" {
    docker_host
    fake_runtime docker "" 'exit 1'
    run destroy postgres
    assert_failure 2
    assert_called "docker rmi docker.io/dpage/pgadmin4:9.20"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
    local item
    for item in "container ailab-postgres" "network ailab-postgres" \
        "volume ailab-pgadmin-data" "image docker.io/dpage/pgadmin4:9.20"; do
        assert_output_contains "Couldn't remove $item: Docker isn't answering"
    done
    [ -f "$(compose_dir)/postgres/compose.yaml" ]

    fake_runtime docker
    run destroy postgres
    assert_success
    [ ! -e "$(compose_dir)/postgres" ]
}

# ── Both runtimes ─────────────────────────────────────────────

@test "each stack removes exactly its own containers, volumes and images" {
    local rt stack
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        for stack in postgres dashboard llm object-storage; do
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

# Without -f the runtime keeps an image another container still uses.
@test "images are never force-removed" {
    podman_host
    run destroy dashboard
    assert_success
    assert_called "podman rmi localhost/ailab-dashboard:2026-12-16"
    refute_called "rmi -f"
    refute_called "rmi --force"
}

@test "the image removed is the version pinned on this server" {
    podman_host
    mkdir -p "$HOME/.config/ai-engineering-lab"
    echo "docker.io/pgvector/pgvector:0.8.7-pg17-trixie docker.io/pgvector/pgvector:0.8.6-pg17-trixie" \
        > "$HOME/.config/ai-engineering-lab/image-pins"
    run destroy postgres
    assert_success
    assert_called "podman rmi docker.io/pgvector/pgvector:0.8.6-pg17-trixie"
    assert_equal "$(grep -cxF 'podman rmi docker.io/pgvector/pgvector:0.8.7-pg17-trixie' "$STUB_LOG")" 0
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
    run lib 'destroy_stack postgres <<< n'
    assert_output_contains "PostgreSQL + pgAdmin"
    assert_output_contains "ailab-postgres-data ailab-pgadmin-data"
    assert_output_contains "docker.io/dpage/pgadmin4:9.20"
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
            run lib 'destroy_stack postgres <<< "$1"' "$answer"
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
    run lib 'destroy_stack postgres < /dev/null'
    assert_failure 1
    assert_output_contains "Aborted."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "accepting the confirmation destroys the stack" {
    podman_host
    run lib 'destroy_stack postgres <<< y'
    assert_success
    assert_called "podman volume rm ailab-pgadmin-data"
    [ ! -e "$QUADLET_DIR/ailab-pgadmin.container" ]
}

@test "--no-confirm asks nothing" {
    podman_host
    # Without a terminal the real prompt prints nothing, so watch the call.
    run lib 'ui_confirm() { echo ASKED; return 1; }; destroy_stack --no-confirm postgres'
    assert_success
    refute_output_contains "ASKED"
    refute_output_contains "This will permanently delete"
}

# ── Reporting ─────────────────────────────────────────────────

@test "a volume that can't be removed isn't reported as destroyed" {
    podman_host
    # The volume exists, but another container holds it.
    fake_runtime podman "" '[ "$1 $2 ${3:-}" != "volume rm ailab-pgadmin-data" ]'
    run destroy postgres
    assert_failure 2
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
    assert_output_contains "Couldn't remove volume ailab-pgadmin-data (still in use?)"
    assert_output_contains "PostgreSQL + pgAdmin was not fully destroyed."
    refute_output_contains "Couldn't remove volume ailab-postgres-data"
}

@test "whatever is left is named, and the rest is still removed" {
    local rt item
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        for item in "container ailab-postgres" "network ailab-postgres" "volume ailab-postgres-data" \
            "image docker.io/pgvector/pgvector:0.8.7-pg17-trixie"; do
            : > "$STUB_LOG"
            case "$item" in
                container*) fake_runtime "$rt" "" "$(holding "rm -f ${item#* }")" ;;
                image*) fake_runtime "$rt" "" "$(holding "rmi ${item#* }")" ;;
                *) fake_runtime "$rt" "" "$(holding "${item% *} rm ${item#* }")" ;;
            esac
            run destroy postgres
            assert_failure 2
            assert_output_contains "Couldn't remove $item (still in use?)"
            assert_equal "$rt $item: $(grep -c "Couldn't" <<< "$output")" "$rt $item: 1"
            refute_output_contains "PostgreSQL + pgAdmin destroyed."
            assert_called "$rt volume rm ailab-pgadmin-data"
            assert_called "$rt rmi docker.io/dpage/pgadmin4:9.20"
        done
    done
}

@test "podman: a runtime that isn't answering is reported, not taken as gone" {
    podman_host
    fake_runtime podman "" 'exit 1'
    run destroy postgres
    assert_failure 2
    assert_output_contains "Couldn't remove container ailab-postgres: Podman isn't answering"
    assert_output_contains "Couldn't remove network ailab-postgres: Podman isn't answering"
    assert_output_contains "Couldn't remove volume ailab-pgadmin-data: Podman isn't answering"
    assert_output_contains "Couldn't remove image docker.io/pgvector/pgvector:0.8.7-pg17-trixie: Podman isn't answering"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
}

@test "podman: a service that can't be stopped is reported" {
    podman_host
    stub systemctl '[ "$2 $3" != "stop ailab-pgadmin.service" ]'
    run destroy postgres
    assert_failure 2
    assert_output_contains "Couldn't stop service ailab-pgadmin.service"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
}

@test "podman: a failed systemd reload is reported" {
    podman_host
    stub systemctl '[ "$2" != daemon-reload ]'
    run lib 'destroy_stack --no-confirm postgres || exit $?'
    assert_failure 2
    assert_output_contains "systemd didn't reload"
    assert_called "podman volume rm ailab-pgadmin-data"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
}

@test "podman: a definition that can't be deleted is reported" {
    podman_host
    local real
    real=$(PATH="${PATH#*:}" type -P rm)
    stub rm "case \"\$*\" in */ailab-pgadmin.container) exit 1 ;; esac; exec '$real' \"\$@\""
    run lib 'destroy_stack --no-confirm postgres || exit $?'
    assert_failure 2
    assert_output_contains "Couldn't remove file $QUADLET_DIR/ailab-pgadmin.container"
    [ ! -e "$QUADLET_DIR/ailab-pgadmin-data.volume" ]
}

@test "docker: the compose folder stays while a container, network or volume is left" {
    docker_host
    local cmd
    for cmd in "rm -f ailab-pgadmin" "network rm ailab-postgres" "volume rm ailab-pgadmin-data"; do
        fake_runtime docker "" "$(holding "$cmd")"
        run destroy postgres
        assert_failure 2
        assert_output_contains "Kept $(compose_dir)/postgres"
        [ -f "$(compose_dir)/postgres/compose.yaml" ]
    done
}

@test "docker: an image left behind doesn't keep the compose folder" {
    docker_host
    fake_runtime docker "" "$(holding "rmi docker.io/dpage/pgadmin4:9.20")"
    run destroy postgres
    assert_failure 2
    [ ! -e "$(compose_dir)/postgres" ]
}

# ── Shared images ─────────────────────────────────────────────

# A runtime that won't remove the dashboard image because a container uses it.
# image_held_by <runtime> <name as inspect prints it>
image_held_by() {
    fake_runtime "$1" "" "case \"\$*\" in
    'rmi '*) exit 1 ;;
    'image inspect -f '*) echo sha256:dash ;;
    'ps -aq') printf '%s\\n' c1 c2 ;;
    'container inspect -f '*' c1 c2') printf '%s\\n' 'sha256:other /unrelated' 'sha256:dash $2' ;;
esac"
}

@test "an image another container uses is kept, and that's not a failure" {
    local rt name
    stub systemctl
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        use_runtime "$rt"
        # Docker prints a / before the name, Podman doesn't.
        name=my-container
        [ "$rt" = docker ] && name=/my-container
        image_held_by "$rt" "$name"
        run destroy dashboard
        assert_success
        assert_output_contains "Kept image localhost/ailab-dashboard:2026-12-16 (another container uses it)"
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
        name=ailab-dashboard
        [ "$rt" = docker ] && name=/ailab-dashboard
        image_held_by "$rt" "$name"
        run destroy dashboard
        assert_failure 2
        assert_output_contains "Couldn't remove image localhost/ailab-dashboard:2026-12-16"
        refute_output_contains "Kept image"
    done
}

# ── Callers ───────────────────────────────────────────────────

# Docker with every stack installed, where one volume can't be removed.
held_volume_host() {
    rootless_docker_host
    fake_runtime docker "" "$(holding "volume rm ailab-postgres-data")"
}

@test "destroy.sh: destroying all goes on past a failure and ends in error" {
    held_volume_host
    # The last menu entry is "all"; then the confirmation and the typed YES.
    local all
    all=$(($(lib 'echo ${#STACK_ORDER[@]}') + 1))
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< "$all"$'\ny\nYES'
    assert_failure 1
    assert_called "docker volume rm ailab-pgadmin-data"
    assert_called "docker volume rm ailab-dashboard-app"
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
    rootless_docker_host
    run bash "$REPO_ROOT/scripts/destroy.sh" <<< $'1\ny'
    assert_success
    assert_output_contains "Destroy complete"
}

@test "reset.sh: goes on past a failure and ends in error" {
    held_volume_host
    run run_script reset.sh --yes --keep-settings --keep-firewall
    assert_failure 1
    assert_called "docker volume rm ailab-pgadmin-data"
    assert_called "docker volume rm ailab-dashboard-app"
    assert_output_contains "What's left"
    assert_output_contains "Uninstall / reset incomplete"
    refute_output_contains "Uninstall / reset complete"
}

@test "reset.sh: a full reset that clears what was left succeeds" {
    podman_host
    local gone="$BATS_TEST_TMPDIR/reset-done"
    fake_runtime podman "" "case \"\$*\" in
    'system reset --force') touch '$gone' ;;
    'volume rm ailab-postgres-data') [ -e '$gone' ] ;;
    'volume inspect ailab-postgres-data') [ ! -e '$gone' ] ;;
esac"
    run run_script reset.sh --yes --full --keep-settings --keep-firewall
    assert_success
    assert_output_contains "Checking the stacks that weren't fully removed again"
    assert_output_contains "Uninstall / reset complete"
}

@test "reset.sh: a parked stack that can't be removed is kept for a rerun" {
    rootless_docker_host
    local parked="$HOME/.config/ai-engineering-lab/parked/podman"
    mkdir -p "$parked/postgresql" "$parked/dashboard"
    touch "$parked/postgresql/ailab-postgres.container" "$parked/dashboard/ailab-dashboard.container"
    fake_runtime podman "" "$(holding "volume rm ailab-postgres-data")"
    run run_script reset.sh --yes --keep-settings --keep-firewall
    assert_failure 1
    [ -e "$parked/postgresql/ailab-postgres.container" ]
    [ ! -e "$parked/dashboard" ]
    # The active runtime's stacks are still removed.
    assert_called "docker volume rm ailab-pgadmin-data"
    assert_output_contains "Stacks on Podman (inactive)"
}
