#!/usr/bin/env bats
# destroy_stack: removes one stack's services, containers, definitions,
# networks, volumes and images, and nothing else.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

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

# ── Docker ────────────────────────────────────────────────────

@test "postgres is torn down in order, and nothing else is called" {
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

@test "only the stack's compose folder is deleted" {
    docker_host
    write_env 'POSTGRES_PASSWORD=secret'
    mkdir -p "$HOME/.config/containers/systemd"
    touch "$HOME/.config/containers/systemd/my-notes.txt"
    local before expected
    before=$(snapshot)
    expected=$(grep -vF "/compose/postgres/" <<< "$before")
    run destroy postgres
    assert_success
    [ ! -e "$(compose_dir)/postgres" ]
    # The other stacks, .env, the conf and files the user keeps are untouched.
    assert_equal "$(snapshot)" "$expected"
}

@test "compose stops the project while its files still exist" {
    docker_host
    local file
    file="$(compose_dir)/postgres/compose.yaml"
    fake_runtime docker "" "case \"\$*\" in *' down '*) [ -f '$file' ] && touch '$BATS_TEST_TMPDIR/had-file' ;; esac"
    run destroy postgres
    assert_success
    [ -e "$BATS_TEST_TMPDIR/had-file" ]
}

@test "compose gets every file listed for the project" {
    docker_host
    local dir
    dir="$(compose_dir)/dashboard"
    printf '%s\n' compose.yaml override.yaml > "$dir/.compose-files"
    run destroy dashboard
    assert_success
    assert_called "-f $dir/compose.yaml -f $dir/override.yaml down --remove-orphans"
}

@test "without a compose folder, containers and volumes are still removed" {
    use_runtime docker
    run destroy dashboard
    assert_success
    refute_called "compose"
    assert_called "docker rm -f ailab-dashboard"
    assert_called "docker volume rm ailab-dashboard-app"
}

@test "a stack's network list is what gets removed, nothing more" {
    docker_host
    run lib 'STACK_NETWORKS[postgres]="ailab-one,ailab-two"; destroy_stack --no-confirm postgres'
    assert_success
    assert_called "docker network rm ailab-one"
    assert_called "docker network rm ailab-two"
    refute_called "docker network rm ailab-postgres"
}

@test "a network that doesn't exist isn't removed" {
    docker_host
    fake_runtime docker "" '[ "$1 $2" != "network inspect" ]'
    run destroy dashboard
    assert_success
    refute_called "network rm"
    refute_output_contains "Removing network"
}

@test "destroying a stack never removes the shared network" {
    docker_host
    local stack
    for stack in $(lib 'echo "${STACK_ORDER[@]}"'); do
        run destroy "$stack"
        assert_success
    done
    ! grep -qxF "docker network rm ailab-net" "$STUB_LOG" || _fail "removed ailab-net" "$(cat "$STUB_LOG")"
}

@test "systemd is left alone" {
    docker_host
    run destroy postgres
    assert_success
    refute_called "systemctl"
}

@test "a stack that isn't installed is destroyed without error, twice" {
    use_runtime docker
    fake_runtime docker "" "$NOTHING_THERE"
    run destroy postgres
    assert_success
    assert_output_contains "PostgreSQL + pgAdmin destroyed."
    refute_output_contains "Couldn't"
    run destroy postgres
    assert_success
}

@test "destroying an installed stack twice succeeds and changes nothing the second time" {
    docker_host
    run destroy postgres
    assert_success
    local after
    after=$(snapshot)
    run destroy postgres
    assert_success
    assert_equal "$(snapshot)" "$after"
}

@test "a failing runtime doesn't stop the teardown, and a rerun succeeds" {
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

@test "each stack removes exactly its own containers, volumes and images" {
    local stack
    docker_host
    for stack in postgres dashboard llm object-storage; do
        : > "$STUB_LOG"
        run destroy "$stack"
        assert_success
        assert_equal "$stack: $(sed -n "s/^docker rm -f //p" "$STUB_LOG")" \
            "$stack: $(lib 'tr , "\n" <<< "${STACK_SERVICES[$1]}" | sed "s/\.service$//"' "$stack")"
        assert_equal "$stack: $(sed -n "s/^docker volume rm //p" "$STUB_LOG")" \
            "$stack: $(lib 'tr , "\n" <<< "${STACK_VOLUMES[$1]}"' "$stack")"
        assert_equal "$stack: $(sed -n "s/^docker rmi //p" "$STUB_LOG")" \
            "$stack: $(lib 'tr , "\n" <<< "${STACK_IMAGES[$1]}"' "$stack")"
        refute_called "prune"
        refute_called "reset --"
    done
}

# Without -f the runtime keeps an image another container still uses.
@test "images are never force-removed" {
    docker_host
    run destroy dashboard
    assert_success
    assert_called "docker rmi localhost/ailab-dashboard:2026-12-16"
    refute_called "rmi -f"
    refute_called "rmi --force"
}

@test "the image removed is the version pinned on this server" {
    docker_host
    mkdir -p "$HOME/.config/ai-engineering-lab"
    echo "docker.io/pgvector/pgvector:0.8.7-pg17-trixie docker.io/pgvector/pgvector:0.8.6-pg17-trixie" \
        > "$HOME/.config/ai-engineering-lab/image-pins"
    run destroy postgres
    assert_success
    assert_called "docker rmi docker.io/pgvector/pgvector:0.8.6-pg17-trixie"
    assert_equal "$(grep -cxF 'docker rmi docker.io/pgvector/pgvector:0.8.7-pg17-trixie' "$STUB_LOG")" 0
}

@test "an empty, unknown or missing stack name fails and touches nothing" {
    local before
    docker_host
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
}

# ── Confirmation ──────────────────────────────────────────────

@test "the confirmation names the stack, its volumes and images" {
    docker_host
    run lib 'destroy_stack postgres <<< n'
    assert_output_contains "PostgreSQL + pgAdmin"
    assert_output_contains "ailab-postgres-data ailab-pgadmin-data"
    assert_output_contains "docker.io/dpage/pgadmin4:9.20"
}

@test "declining the confirmation changes nothing" {
    local answer before
    docker_host
    before=$(snapshot)
    for answer in n N no "" maybe " "; do
        run lib 'destroy_stack postgres <<< "$1"' "$answer"
        assert_failure 1
        assert_output_contains "Aborted."
        refute_output_contains "Destroying"
    done
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "no input at all counts as declining" {
    docker_host
    local before
    before=$(snapshot)
    run lib 'destroy_stack postgres < /dev/null'
    assert_failure 1
    assert_output_contains "Aborted."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "accepting the confirmation destroys the stack" {
    docker_host
    run lib 'destroy_stack postgres <<< y'
    assert_success
    assert_called "docker volume rm ailab-pgadmin-data"
    [ ! -e "$(compose_dir)/postgres" ]
}

@test "--no-confirm asks nothing" {
    docker_host
    # Without a terminal the real prompt prints nothing, so watch the call.
    run lib 'ui_confirm() { echo ASKED; return 1; }; destroy_stack --no-confirm postgres'
    assert_success
    refute_output_contains "ASKED"
    refute_output_contains "This will permanently delete"
}

# ── Reporting ─────────────────────────────────────────────────

@test "a volume that can't be removed isn't reported as destroyed" {
    docker_host
    # The volume exists, but another container holds it.
    fake_runtime docker "" '[ "$1 $2 ${3:-}" != "volume rm ailab-pgadmin-data" ]'
    run destroy postgres
    assert_failure 2
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
    assert_output_contains "Couldn't remove volume ailab-pgadmin-data (still in use?)"
    assert_output_contains "PostgreSQL + pgAdmin was not fully destroyed."
    refute_output_contains "Couldn't remove volume ailab-postgres-data"
}

@test "whatever is left is named, and the rest is still removed" {
    local item
    docker_host
    for item in "container ailab-postgres" "network ailab-postgres" "volume ailab-postgres-data" \
        "image docker.io/pgvector/pgvector:0.8.7-pg17-trixie"; do
        : > "$STUB_LOG"
        case "$item" in
            container*) fake_runtime docker "" "$(holding "rm -f ${item#* }")" ;;
            image*) fake_runtime docker "" "$(holding "rmi ${item#* }")" ;;
            *) fake_runtime docker "" "$(holding "${item% *} rm ${item#* }")" ;;
        esac
        run destroy postgres
        assert_failure 2
        assert_output_contains "Couldn't remove $item (still in use?)"
        assert_equal "$item: $(grep -c "Couldn't" <<< "$output")" "$item: 1"
        refute_output_contains "PostgreSQL + pgAdmin destroyed."
        assert_called "docker volume rm ailab-pgadmin-data"
        assert_called "docker rmi docker.io/dpage/pgadmin4:9.20"
    done
}

@test "the compose folder stays while a container, network or volume is left" {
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

@test "an image left behind doesn't keep the compose folder" {
    docker_host
    fake_runtime docker "" "$(holding "rmi docker.io/dpage/pgadmin4:9.20")"
    run destroy postgres
    assert_failure 2
    [ ! -e "$(compose_dir)/postgres" ]
}

@test "a compose folder that can't be deleted is reported" {
    docker_host
    local real
    real=$(PATH="${PATH#*:}" type -P rm)
    stub rm "case \"\$*\" in */compose/postgres) exit 1 ;; esac; exec '$real' \"\$@\""
    run destroy postgres
    assert_failure 2
    assert_output_contains "Couldn't remove folder $(compose_dir)/postgres"
    refute_output_contains "PostgreSQL + pgAdmin destroyed."
    assert_called "docker rmi docker.io/dpage/pgadmin4:9.20"
}

# ── Shared images ─────────────────────────────────────────────

# A runtime that won't remove the dashboard image because a container uses it.
# image_held_by <name as inspect prints it>
image_held_by() {
    fake_runtime docker "" "case \"\$*\" in
    'rmi '*) exit 1 ;;
    'image inspect -f '*) echo sha256:dash ;;
    'ps -aq') printf '%s\\n' c1 c2 ;;
    'container inspect -f '*' c1 c2') printf '%s\\n' 'sha256:other /unrelated' 'sha256:dash $1' ;;
esac"
}

@test "an image another container uses is kept, and that's not a failure" {
    docker_host
    # Docker prints a / before the container's name.
    image_held_by /my-container
    run destroy dashboard
    assert_success
    assert_output_contains "Kept image localhost/ailab-dashboard:2026-12-16 (another container uses it)"
    assert_output_contains "$(lib 'echo "${STACK_NAMES[dashboard]}"') destroyed."
    refute_called "rmi -f"
    refute_called "rmi --force"
}

@test "an image only the stack's own container still uses is reported" {
    docker_host
    image_held_by /ailab-dashboard
    run destroy dashboard
    assert_failure 2
    assert_output_contains "Couldn't remove image localhost/ailab-dashboard:2026-12-16"
    refute_output_contains "Kept image"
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
    rootless_docker_host
    local gone="$BATS_TEST_TMPDIR/reset-done"
    fake_runtime docker "" "case \"\$*\" in
    'system prune -a -f --volumes') touch '$gone' ;;
    'volume rm ailab-postgres-data') [ -e '$gone' ] ;;
    'volume inspect ailab-postgres-data') [ ! -e '$gone' ] ;;
esac"
    run run_script reset.sh --yes --full --keep-settings --keep-firewall
    assert_success
    assert_output_contains "Checking the stacks that weren't fully removed again"
    assert_output_contains "Uninstall / reset complete"
}
