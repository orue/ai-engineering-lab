#!/usr/bin/env bats
# Leftovers of stacks the project no longer has: finding them from what is
# deployed, listing them, removing them, and asking about each volume.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; no_stack_files; }

# ── Fixtures ──────────────────────────────────────────────────

# Compose project folders of two removed stacks.
old_compose() {
    local name
    for name in mongodb webui; do
        mkdir -p "$(compose_dir)/$name"
        echo "name: $name" > "$(compose_dir)/$name/compose.yaml"
    done
}

# collect_leftovers' arrays, one "<ARRAY> <item>" per line, paths shortened to
# their last part.
SHOW='for a in DEFS CONTAINERS NETWORKS VOLUMES IMAGES; do
    declare -n items="LEFTOVER_$a"
    for x in "${items[@]}"; do echo "$a ${x##*/}"; done
    unset -n items
done'
collect() { lib "collect_leftovers; $SHOW"; }

# Stub calls that change something.
changes() { grep -E '(^| )(rm|rmi|stop|disable|down|prune)( |$)' "$STUB_LOG" || true; }

# ── Finding definitions ───────────────────────────────────────

@test "installed stacks' compose folders aren't leftovers" {
    docker_host
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "compose folders that aren't stacks are leftovers" {
    docker_host
    old_compose
    touch "$(compose_dir)/a-file"
    run lib leftover_definitions
    assert_success
    assert_output "$(compose_dir)/mongodb
$(compose_dir)/webui"
}

@test "a dropped stack's compose folder is a leftover" {
    docker_host
    run lib 'STACK_ORDER=(postgres object-storage llm jupyter); unset "STACK_NAMES[dashboard]"; leftover_definitions'
    assert_success
    assert_output "$(compose_dir)/dashboard"
}

@test "a folder from before the ailab- prefix is a leftover, one with it isn't" {
    docker_host
    mkdir -p "$(compose_dir)/postgres"
    printf '%s\n' 'name: postgres' 'services:' '  postgresql:' '    container_name: postgresql' \
        > "$(compose_dir)/postgres/compose.yaml"
    run lib leftover_definitions
    assert_success
    assert_output "$(compose_dir)/postgres"
    cp "$REPO_ROOT/compose/postgres/compose.yaml" "$(compose_dir)/postgres/compose.yaml"
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "no compose folder has no leftovers" {
    use_runtime docker
    run lib leftover_definitions
    assert_success
    assert_output ""
    mkdir -p "$(compose_dir)"
    run lib leftover_definitions
    assert_success
    assert_output ""
}

# ── Collecting what they created ──────────────────────────────

@test "without leftover definitions the runtime isn't queried" {
    docker_host
    run collect
    assert_success
    assert_output ""
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "collects what carries a leftover project's label" {
    docker_host
    fake_world docker
    old_compose
    in_project mongodb containers mongodb
    in_project mongodb networks mongodb_default
    in_project mongodb volumes mongodb-data
    in_project webui containers webui
    in_project monitoring containers grafana
    exists container mongodb mongodb-data models
    exists container webui
    exists container grafana grafana-data
    exists network mongodb_default
    exists volume mongodb-data
    exists volume models
    exists volume grafana-data
    run collect
    assert_success
    assert_output "DEFS mongodb
DEFS webui
CONTAINERS mongodb
CONTAINERS webui
NETWORKS mongodb_default
VOLUMES mongodb-data
VOLUMES models"
    refute_called "com.docker.compose.project=monitoring"
}

@test "only resources that still exist are collected" {
    docker_host
    fake_world docker
    old_compose
    in_project mongodb containers mongodb
    in_project mongodb networks mongodb_default
    in_project mongodb volumes mongodb-data
    run collect
    assert_success
    assert_output "DEFS mongodb
DEFS webui"
}

@test "a volume a leftover container mounts is collected, once" {
    docker_host
    fake_world docker
    old_compose
    in_project mongodb containers mongodb
    in_project mongodb volumes mongodb-data
    in_project webui containers webui
    exists container mongodb mongodb-data models
    exists container webui models
    exists volume mongodb-data
    exists volume models
    run collect
    assert_success
    assert_equal "$(grep '^VOLUMES' <<< "$output")" "VOLUMES mongodb-data
VOLUMES models"
}

@test "images a leftover names are collected unless a current stack uses them" {
    docker_host
    fake_world docker
    mkdir -p "$(compose_dir)/mongodb"
    printf '%s\n' 'name: mongodb' 'services:' '  mongodb:' '    image: docker.io/library/mongo:8.0' \
        '  tool:' '    image: docker.io/dpage/pgadmin4:9.20' > "$(compose_dir)/mongodb/compose.yaml"
    run lib 'STACK_IMAGES[postgres]="docker.io/dpage/pgadmin4:9.20"; collect_leftovers; '"$SHOW"
    assert_success
    assert_equal "$(grep '^IMAGES' <<< "$output")" "IMAGES mongo:8.0"
}

@test "collecting twice gives the same result" {
    docker_host
    fake_world docker
    old_compose
    in_project mongodb containers mongodb
    exists container mongodb
    run lib "collect_leftovers; $SHOW"
    local once="$output"
    run lib "collect_leftovers; collect_leftovers; $SHOW"
    assert_output "$once"
}

@test "collecting and listing change nothing" {
    local before
    docker_host
    fake_world docker
    old_compose
    exists container mongodb mongodb-data
    exists network mongodb_default
    exists volume mongodb-data
    in_project mongodb containers mongodb
    in_project mongodb networks mongodb_default
    in_project mongodb volumes mongodb-data
    before=$(snapshot)
    : > "$STUB_LOG"
    run lib 'collect_leftovers; print_leftovers'
    assert_success
    assert_equal "$(changes)" ""
    assert_equal "$(snapshot)" "$before"
}

@test "print_leftovers shows every item and marks volumes as asked separately" {
    docker_host
    fake_world docker
    old_compose
    in_project mongodb containers mongodb
    in_project mongodb networks mongodb_default
    in_project mongodb volumes mongodb-data
    exists container mongodb
    exists network mongodb_default
    exists volume mongodb-data
    run lib 'collect_leftovers; print_leftovers'
    assert_success
    assert_output_contains "Definition      $(compose_dir)/mongodb"
    assert_output_contains "Container       mongodb"
    assert_output_contains "Network         mongodb_default"
    assert_output_contains "Volume (data)   mongodb-data  (asked separately)"
}

# Old projects that carry labels on, and containers that mount, what the
# current stacks use.
@test "what a current stack uses is never collected" {
    local kind name
    docker_host
    fake_world docker
    local -a mounts=()
    while read -r kind name; do
        [ -n "$name" ] || continue
        exists "$kind" "$name"
        case "$kind" in
            container) in_project old containers "$name" ;;
            volume) mounts+=("$name"); in_project old volumes "$name" ;;
            network) in_project old networks "$name" ;;
        esac
    done < <(lib 'for s in "${STACK_ORDER[@]}"; do
        for x in ${STACK_SERVICES[$s]//,/ }; do echo "container ${x%.service}"; done
        for x in ${STACK_VOLUMES[$s]//,/ }; do echo "volume $x"; done
        for x in ${STACK_NETWORKS[$s]//,/ }; do echo "network $x"; done
    done; echo "network $AI_ENGINEERING_LAB_NETWORK"')
    [ ${#mounts[@]} -gt 0 ]
    mkdir -p "$(compose_dir)/old"
    in_project old containers gone
    exists container gone "${mounts[@]}" gone-data
    exists volume gone-data
    run collect
    assert_success
    assert_equal "$(grep -E '^(CONTAINERS|NETWORKS|VOLUMES)' <<< "$output")" "CONTAINERS gone
VOLUMES gone-data"
}

# ── Removing ──────────────────────────────────────────────────

@test "removal takes down each leftover project and deletes its folder" {
    docker_host
    fake_world docker
    local before dir
    dir=$(compose_dir)
    before=$(snapshot)
    old_compose
    in_project mongodb containers mongodb
    in_project mongodb networks mongodb_default
    exists container mongodb
    exists network mongodb_default
    run lib 'collect_leftovers; : > "$STUB_LOG"; remove_leftovers'
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "docker compose -p mongodb --project-directory $dir/mongodb -f $dir/mongodb/compose.yaml down --remove-orphans
docker compose -p webui --project-directory $dir/webui -f $dir/webui/compose.yaml down --remove-orphans
docker rm -f mongodb
docker network rm mongodb_default"
    assert_equal "$(snapshot)" "$before"
    [ ! -e "$dir/mongodb" ]
    [ ! -e "$dir/webui" ]
}

@test "removal deletes only the leftover folders" {
    docker_host
    fake_world docker
    local before
    before=$(snapshot)
    old_compose
    run lib 'collect_leftovers; remove_leftovers'
    assert_success
    assert_equal "$(snapshot)" "$before"
}

@test "removal never removes a volume" {
    docker_host
    fake_world docker
    old_compose
    exists container mongodb mongodb-data
    exists volume mongodb-data
    in_project mongodb containers mongodb
    in_project mongodb volumes mongodb-data
    : > "$STUB_LOG"
    run lib 'collect_leftovers; remove_leftovers'
    assert_success
    refute_called "volume rm"
    refute_called " -v "
    refute_called "--volumes"
}

@test "removing a leftover's image is never forced" {
    docker_host
    fake_world docker
    mkdir -p "$(compose_dir)/mongodb"
    printf '%s\n' 'name: mongodb' 'services:' '  mongodb:' '    image: docker.io/library/mongo:8.0' \
        > "$(compose_dir)/mongodb/compose.yaml"
    run lib 'collect_leftovers; : > "$STUB_LOG"; remove_leftovers'
    assert_success
    assert_called "docker rmi docker.io/library/mongo:8.0"
    refute_called "rmi -f"
}

@test "with nothing left over, removal deletes nothing" {
    local before
    docker_host
    before=$(snapshot)
    : > "$STUB_LOG"
    run lib 'collect_leftovers; remove_leftovers'
    assert_success
    assert_equal "$(snapshot)" "$before"
    refute_called " rm "
    refute_called " down "
}

# ── Volumes ───────────────────────────────────────────────────

# ask <answers> [argument] — remove_leftover_volumes for volumes one and two.
ask() {
    lib 'LEFTOVER_VOLUMES=(one two); remove_leftover_volumes $2 <<< "$1"' "$1" "${2:-}"
}
# The same with a ui_confirm that prints its question and answers $1: without a
# terminal the real one shows no prompt.
ask_shown() {
    lib 'answer=$1; ui_confirm() { echo "ASK: $1"; [ "$answer" = y ]; }
        LEFTOVER_VOLUMES=(one two); remove_leftover_volumes ${2:-}' "$@"
}

@test "each volume is asked about, and only a yes deletes it" {
    use_runtime docker
    run ask $'n\ny'
    assert_success
    assert_equal "$(grep 'volume rm' "$STUB_LOG")" "docker volume rm two"
    assert_output_contains "Kept volume one. To remove it later: docker volume rm one"
    assert_output_contains "Removed volume two"
}

@test "enter, other answers and end of input keep the volumes" {
    use_runtime docker
    local answers
    for answers in "" $'\n' $'no\nmaybe' n; do
        run ask "$answers"
        assert_success
        assert_output_contains "Kept volume one."
        assert_output_contains "Kept volume two."
    done
    run lib 'LEFTOVER_VOLUMES=(one two); remove_leftover_volumes < /dev/null'
    assert_success
    refute_called "volume rm"
}

@test "--keep asks nothing and deletes nothing, even if the answer would be yes" {
    use_runtime docker
    run ask_shown y --keep
    assert_success
    refute_called "volume rm"
    refute_output_contains "ASK:"
    assert_output_contains "To remove it later: docker volume rm two"
}

@test "the hint uses docker, with sudo when the lab needs it" {
    use_runtime docker
    run lib 'LEFTOVER_VOLUMES=(one); remove_leftover_volumes --keep'
    assert_output_contains "To remove it later: docker volume rm one"
    stub sudo '"$@"'
    run lib 'LEFTOVER_VOLUMES=(one); _ENGINE_SUDO=true; remove_leftover_volumes --keep'
    assert_output_contains "To remove it later: sudo docker volume rm one"
}

@test "a volume that can't be removed gets a warning, and the next is still asked" {
    use_runtime docker
    fake_runtime docker "" '[ "$1 $2 ${3:-}" != "volume rm one" ]'
    run ask $'y\ny'
    assert_success
    assert_output_contains "Couldn't remove volume one (still in use?)"
    refute_output_contains "Removed volume one"
    assert_output_contains "Removed volume two"
}

@test "the size is read without pulling, from a read-only mount" {
    use_runtime docker
    fake_runtime docker "" 'if [ "$1" = run ]; then printf "12M\t/v\n"; fi'
    run ask_shown n
    assert_success
    assert_called "docker run --rm --pull=never -v one:/v:ro docker.io/library/alpine:3.24.4 du -sh /v"
    assert_output_contains "ASK: Delete volume one (12M)? Its data can't be recovered."
    assert_output_contains "Kept volume one (12M)."
}

@test "with no leftover volumes nothing is asked or deleted" {
    use_runtime docker
    run lib 'LEFTOVER_VOLUMES=(); remove_leftover_volumes < /dev/null'
    assert_success
    assert_output ""
    refute_called "volume rm"
}


@test "volumes are still asked about when the helper image is absent" {
    use_runtime docker
    # --pull=never fails when the image isn't present.
    fake_runtime docker "" '[ "$1" != run ] || exit 125'
    run ask_shown n
    assert_success
    assert_output_contains "ASK: Delete volume one?"
    assert_output_contains "ASK: Delete volume two?"
}
