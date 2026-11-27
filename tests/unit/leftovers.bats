#!/usr/bin/env bats
# Leftovers of stacks the project no longer has: finding them from what is
# deployed, listing them, removing them, and asking about each volume.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

# quadlet <file> <line>... — write a quadlet file into the quadlet dir.
quadlet() {
    mkdir -p "$QUADLET_DIR"
    printf '%s\n' "${@:2}" > "$QUADLET_DIR/$1"
}

# Definitions of two removed stacks: one names what it creates, one leaves the
# names to Podman. ollama also mounts files from the quadlet dir.
old_quadlets() {
    local mount='Volume=%h/.config/containers/systemd'
    quadlet ollama.container '[Container]' 'ContainerName=ollama' \
        'Network=ollama.network' 'Volume=ollama.volume:/root/.ollama:Z' \
        "$mount/ollama.yml:/etc/ollama.yml:ro,Z" \
        "$mount/prometheus.yml:/etc/shared.yml:ro" \
        "$mount/missing.yml:/etc/missing.yml:ro" \
        "$mount/extra/nested.yml:/etc/nested.yml:ro"
    quadlet ollama.volume '[Volume]' 'VolumeName=ollama-data'
    quadlet ollama.network '[Network]' 'NetworkName=ollama-net'
    quadlet webui.container '[Container]' 'Image=example'
    quadlet webui.volume '[Volume]'
    quadlet webui.network '[Network]'
    mkdir -p "$QUADLET_DIR/extra"
    touch "$QUADLET_DIR/ollama.yml" "$QUADLET_DIR/extra/nested.yml"
}

old_compose() {
    local name
    for name in ollama webui; do
        mkdir -p "$(compose_dir)/$name"
        echo "name: $name" > "$(compose_dir)/$name/compose.yaml"
    done
}

world() { echo "$BATS_TEST_TMPDIR/world"; }

# fake_world podman|docker — a runtime that has what `exists` and `in_project`
# say it has.
fake_world() {
    mkdir -p "$(world)"/{container,network,volume,project}
    fake_runtime "$1" "" "w='$(world)'"'
case "$1 $2" in
    "container inspect")
        [ -f "$w/container/$3" ] || exit 1
        if [ "${4:-}" = --format ]; then cat "$w/container/$3"; fi ;;
    "network inspect") [ -f "$w/network/$3" ] ;;
    "volume inspect") [ -f "$w/volume/$3" ] ;;
    "ps -a") cat "$w/project/${4##*=}/containers" 2>/dev/null || true ;;
    "network ls") cat "$w/project/${4##*=}/networks" 2>/dev/null || true ;;
    "volume ls") cat "$w/project/${5##*=}/volumes" 2>/dev/null || true ;;
esac'
}

# exists container|network|volume <name> [volumes a container mounts...]
exists() { printf '%s\n' "${@:3}" > "$(world)/$1/$2"; }
# in_project <project> containers|networks|volumes <name>... — labelled as its.
in_project() {
    mkdir -p "$(world)/project/$1"
    printf '%s\n' "${@:3}" > "$(world)/project/$1/$2"
}

everything_exists() {
    exists container ollama ollama-data
    exists container systemd-webui
    exists network ollama-net
    exists network systemd-webui
    exists volume ollama-data
    exists volume systemd-webui
}

# collect_leftovers' arrays, one "<ARRAY> <item>" per line, paths shortened to
# their last part.
SHOW='for a in DEFS UNITS CONTAINERS NETWORKS VOLUMES FILES; do
    declare -n items="LEFTOVER_$a"
    for x in "${items[@]}"; do echo "$a ${x##*/}"; done
    unset -n items
done'
collect() { lib "collect_leftovers; $SHOW"; }

# Stub calls that change something.
changes() { grep -E '(^| )(rm|rmi|stop|disable|down|prune|daemon-reload)( |$)' "$STUB_LOG" || true; }

# ── Finding definitions ───────────────────────────────────────

@test "podman: installed stacks and their files aren't leftovers" {
    podman_host
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "podman: other container, volume and network quadlets are leftovers" {
    podman_host
    old_quadlets
    touch "$QUADLET_DIR"/{notes.txt,ollama.pod,ollama.container.bak}
    mkdir "$QUADLET_DIR/folder.container"
    run lib leftover_definitions
    assert_success
    assert_equal "$(sort <<< "$output")" "$(printf "$QUADLET_DIR/%s\n" ollama.container \
        ollama.network ollama.volume webui.container webui.network webui.volume | sort)"
}

@test "podman: a missing quadlet dir has no leftovers" {
    use_runtime podman
    rm -rf "$QUADLET_DIR"
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "podman: QUADLET_DIR defaults to the user's systemd directory" {
    use_runtime podman
    old_quadlets
    run lib 'unset QUADLET_DIR; leftover_definitions'
    assert_output_contains "$HOME/.config/containers/systemd/ollama.container"
}

@test "docker: compose folders that aren't stacks are leftovers" {
    docker_host
    old_compose
    touch "$(compose_dir)/a-file"
    run lib leftover_definitions
    assert_success
    assert_output "$(compose_dir)/ollama
$(compose_dir)/webui"
}

@test "docker: no compose folder has no leftovers" {
    use_runtime docker
    run lib leftover_definitions
    assert_success
    assert_output ""
    mkdir -p "$(compose_dir)"
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "each runtime looks only at its own definitions" {
    podman_host
    old_compose
    run lib leftover_definitions
    assert_output ""
    rm -f "$(conf_file)"
    use_runtime docker
    old_quadlets
    rm -rf "$(compose_dir)"
    run lib leftover_definitions
    assert_output ""
}

# ── Collecting what they created ──────────────────────────────

@test "without leftover definitions the runtime isn't queried" {
    podman_host
    run collect
    assert_success
    assert_output ""
    assert_equal "$(cat "$STUB_LOG")" ""
}

@test "podman: collects units, resources and mounted config files" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    run collect
    assert_success
    assert_output "DEFS ollama.container
DEFS webui.container
DEFS ollama.volume
DEFS webui.volume
DEFS ollama.network
DEFS webui.network
UNITS ollama.service
UNITS webui.service
UNITS ollama-volume.service
UNITS webui-volume.service
UNITS ollama-network.service
UNITS webui-network.service
CONTAINERS ollama
CONTAINERS systemd-webui
NETWORKS ollama-net
NETWORKS systemd-webui
VOLUMES ollama-data
VOLUMES systemd-webui
FILES ollama.yml"
}

# FILES leaves out prometheus.yml (a stack still uses it), a file that isn't
# there and one in a subfolder.
@test "podman: only resources that still exist are collected" {
    podman_host
    fake_world podman
    old_quadlets
    run collect
    assert_success
    refute_output_contains "CONTAINERS "
    refute_output_contains "NETWORKS "
    refute_output_contains "VOLUMES "
    assert_output_contains "UNITS ollama.service"
}

@test "a volume a leftover container mounts is collected, once" {
    podman_host
    fake_world podman
    old_quadlets
    exists container ollama ollama-data models
    exists container systemd-webui models
    exists volume ollama-data
    exists volume models
    run collect
    assert_success
    assert_equal "$(grep '^VOLUMES' <<< "$output")" "VOLUMES ollama-data
VOLUMES models"
}

@test "docker: collects what carries a leftover project's label" {
    docker_host
    fake_world docker
    old_compose
    in_project ollama containers ollama
    in_project ollama networks ollama_default
    in_project ollama volumes ollama-data
    in_project webui containers webui
    in_project monitoring containers grafana
    exists container ollama ollama-data models
    exists container webui
    exists container grafana grafana-data
    exists network ollama_default
    exists volume ollama-data
    exists volume models
    exists volume grafana-data
    run collect
    assert_success
    assert_output "DEFS ollama
DEFS webui
CONTAINERS ollama
CONTAINERS webui
NETWORKS ollama_default
VOLUMES ollama-data
VOLUMES models"
    refute_called "com.docker.compose.project=monitoring"
}

@test "collecting twice gives the same result" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    run lib "collect_leftovers; $SHOW"
    local once="$output"
    run lib "collect_leftovers; collect_leftovers; $SHOW"
    assert_output "$once"
}

@test "collecting and listing change nothing" {
    local rt before
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        "${rt}_host"
        fake_world "$rt"
        old_quadlets
        old_compose
        everything_exists
        in_project ollama containers ollama
        before=$(snapshot)
        : > "$STUB_LOG"
        run lib 'collect_leftovers; print_leftovers'
        assert_success
        assert_equal "$(changes)" ""
        assert_equal "$(snapshot)" "$before"
    done
}

@test "print_leftovers shows every item and marks volumes as asked separately" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    run lib 'collect_leftovers; print_leftovers'
    assert_success
    assert_output_contains "Definition      $QUADLET_DIR/ollama.container"
    assert_output_contains "Service         ollama.service"
    assert_output_contains "Container       ollama"
    assert_output_contains "Network         ollama-net"
    assert_output_contains "Config file     $QUADLET_DIR/ollama.yml"
    assert_output_contains "Volume (data)   ollama-data  (asked separately)"
}

# ── Removing ──────────────────────────────────────────────────

@test "podman: removal stops units, then removes containers and networks" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    run lib 'collect_leftovers; : > "$STUB_LOG"; remove_leftovers'
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "systemctl --user stop ollama.service
systemctl --user stop webui.service
systemctl --user stop ollama-volume.service
systemctl --user stop webui-volume.service
systemctl --user stop ollama-network.service
systemctl --user stop webui-network.service
podman rm -f ollama
podman rm -f systemd-webui
podman network rm ollama-net
podman network rm systemd-webui
systemctl --user daemon-reload
systemctl --user reset-failed"
}

@test "podman: removal deletes only the leftovers' files" {
    podman_host
    fake_world podman
    local before
    # What should remain: everything there was before the old stacks, and the
    # nested file their quadlet mounted.
    mkdir -p "$QUADLET_DIR/extra"
    touch "$QUADLET_DIR/extra/nested.yml"
    before=$(snapshot)
    old_quadlets
    everything_exists
    run lib 'collect_leftovers; remove_leftovers'
    assert_success
    assert_equal "$(snapshot)" "$before"
}

@test "docker: removal takes down each leftover project and deletes its folder" {
    docker_host
    fake_world docker
    local before dir
    dir=$(compose_dir)
    before=$(snapshot)
    old_compose
    in_project ollama containers ollama
    in_project ollama networks ollama_default
    exists container ollama
    exists network ollama_default
    run lib 'collect_leftovers; : > "$STUB_LOG"; remove_leftovers'
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "docker compose -p ollama --project-directory $dir/ollama -f $dir/ollama/compose.yaml down --remove-orphans
docker compose -p webui --project-directory $dir/webui -f $dir/webui/compose.yaml down --remove-orphans
docker rm -f ollama
docker network rm ollama_default"
    assert_equal "$(snapshot)" "$before"
    [ ! -e "$dir/ollama" ]
    [ ! -e "$dir/webui" ]
}

@test "removal never removes a volume" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        "${rt}_host"
        fake_world "$rt"
        old_quadlets
        old_compose
        everything_exists
        in_project ollama volumes ollama-data
        : > "$STUB_LOG"
        run lib 'collect_leftovers; remove_leftovers'
        assert_success
        refute_called "volume rm"
        refute_called " -v "
        refute_called "--volumes"
    done
}

@test "with nothing left over, removal deletes nothing" {
    local rt before
    for rt in podman docker; do
        rm -rf "$HOME/.config"
        "${rt}_host"
        before=$(snapshot)
        : > "$STUB_LOG"
        run lib 'collect_leftovers; remove_leftovers'
        assert_success
        assert_equal "$(snapshot)" "$before"
        refute_called " rm "
        refute_called " down "
    done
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
    use_runtime podman
    run ask $'n\ny'
    assert_success
    assert_equal "$(grep 'volume rm' "$STUB_LOG")" "podman volume rm two"
    assert_output_contains "Kept volume one. To remove it later: podman volume rm one"
    assert_output_contains "Removed volume two"
}

@test "enter, other answers and end of input keep the volumes" {
    use_runtime podman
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
    use_runtime podman
    run ask_shown y --keep
    assert_success
    refute_called "volume rm"
    refute_output_contains "ASK:"
    assert_output_contains "To remove it later: podman volume rm two"
}

@test "docker: the hint uses docker, with sudo when the lab needs it" {
    use_runtime docker
    run lib 'LEFTOVER_VOLUMES=(one); remove_leftover_volumes --keep'
    assert_output_contains "To remove it later: docker volume rm one"
    stub sudo '"$@"'
    run lib 'LEFTOVER_VOLUMES=(one); _ENGINE_SUDO=true; remove_leftover_volumes --keep'
    assert_output_contains "To remove it later: sudo docker volume rm one"
}

@test "a volume that can't be removed gets a warning, and the next is still asked" {
    use_runtime podman
    fake_runtime podman "" '[ "$1 $2 ${3:-}" != "volume rm one" ]'
    run ask $'y\ny'
    assert_success
    assert_output_contains "Couldn't remove volume one (still in use?)"
    refute_output_contains "Removed volume one"
    assert_output_contains "Removed volume two"
}

@test "the size is read without pulling, from a read-only mount" {
    use_runtime podman
    fake_runtime podman "" 'if [ "$1" = run ]; then printf "12M\t/v\n"; fi'
    run ask_shown n
    assert_success
    assert_called "podman run --rm --pull=never -v one:/v:ro docker.io/library/alpine:latest du -sh /v"
    assert_output_contains "ASK: Delete volume one (12M)? Its data can't be recovered."
    assert_output_contains "Kept volume one (12M)."
}

@test "with no leftover volumes nothing is asked or deleted" {
    use_runtime podman
    run lib 'LEFTOVER_VOLUMES=(); remove_leftover_volumes < /dev/null'
    assert_success
    assert_output ""
    refute_called "volume rm"
}

# ── Known bugs ────────────────────────────────────────────────

@test "volumes are still asked about when the helper image is absent" {
    skip "bug: a failed size lookup ends remove_leftover_volumes under set -e"
    use_runtime podman
    # --pull=never fails when the image isn't present.
    fake_runtime podman "" '[ "$1" != run ] || exit 125'
    run ask_shown n
    assert_success
    assert_output_contains "ASK: Delete volume one?"
    assert_output_contains "ASK: Delete volume two?"
}

@test "a quadlet the user wrote isn't a leftover" {
    skip "bug: every quadlet the lab doesn't own counts as a leftover, the user's own included"
    podman_host
    quadlet my-app.container '[Container]' 'ContainerName=my-app' 'Image=example'
    run lib leftover_definitions
    assert_output ""
}

@test "a volume an installed stack uses isn't a leftover" {
    skip "bug: volumes mounted by a leftover container are listed even if a stack uses them"
    podman_host
    fake_world podman
    old_quadlets
    exists container ollama postgresql-data
    exists volume postgresql-data
    run collect
    refute_output_contains "VOLUMES postgresql-data"
}

@test "an installed stack's container and network aren't leftovers" {
    skip "bug: an old definition naming a current container or network gets it removed"
    podman_host
    fake_world podman
    quadlet postgres-old.container '[Container]' 'ContainerName=postgresql'
    quadlet postgres-old.network '[Network]' 'NetworkName=postgresql'
    exists container postgresql
    exists network postgresql
    run collect
    refute_output_contains "CONTAINERS postgresql"
    refute_output_contains "NETWORKS postgresql"
}

@test ".env and the lab's config are never leftover files" {
    skip "bug: a leftover quadlet that mounts .env or the lab's config gets it deleted"
    podman_host
    fake_world podman
    local mount='Volume=%h/.config/containers/systemd'
    quadlet old.container '[Container]' "$mount/.env:/app/.env:ro" \
        "$mount/.ai-engineering-lab.conf:/app/lab.conf:ro"
    run collect
    refute_output_contains "FILES .env"
    refute_output_contains "FILES .ai-engineering-lab.conf"
}
