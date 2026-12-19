#!/usr/bin/env bats
# Leftovers of stacks the project no longer has: finding them from what is
# deployed, listing them, removing them, and asking about each volume.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; no_stack_files; }

# ── Fixtures ──────────────────────────────────────────────────

# user_quadlet <file> <line>... — write a quadlet file into the quadlet dir.
user_quadlet() {
    mkdir -p "$QUADLET_DIR"
    printf '%s\n' "${@:2}" > "$QUADLET_DIR/$1"
}

# The same for one the lab shipped, which says so in its first line.
quadlet() {
    user_quadlet "$1" "# Managed by ai-engineering-lab: $1" "${@:2}"
}

# Definitions of two removed stacks: one names what it creates, one leaves the
# names to Podman. mongodb also mounts files from the quadlet dir.
old_quadlets() {
    local mount='Volume=%h/.config/containers/systemd'
    quadlet mongodb.container '[Container]' 'ContainerName=mongodb' \
        'Network=mongodb.network' 'Volume=mongodb.volume:/data/db:Z' \
        "$mount/mongodb.yml:/etc/mongodb.yml:ro,Z" \
        "$mount/prometheus.yml:/etc/shared.yml:ro" \
        "$mount/missing.yml:/etc/missing.yml:ro" \
        "$mount/extra/nested.yml:/etc/nested.yml:ro"
    quadlet mongodb.volume '[Volume]' 'VolumeName=mongodb-data'
    quadlet mongodb.network '[Network]' 'NetworkName=mongodb-net'
    quadlet webui.container '[Container]' 'Image=example'
    quadlet webui.volume '[Volume]'
    quadlet webui.network '[Network]'
    mkdir -p "$QUADLET_DIR/extra"
    touch "$QUADLET_DIR/mongodb.yml" "$QUADLET_DIR/extra/nested.yml"
}

old_compose() {
    local name
    for name in mongodb webui; do
        mkdir -p "$(compose_dir)/$name"
        echo "name: $name" > "$(compose_dir)/$name/compose.yaml"
    done
}

everything_exists() {
    exists container mongodb mongodb-data
    exists container systemd-webui
    exists network mongodb-net
    exists network systemd-webui
    exists volume mongodb-data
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
    touch "$QUADLET_DIR"/{notes.txt,mongodb.pod,mongodb.container.bak}
    mkdir "$QUADLET_DIR/folder.container"
    run lib leftover_definitions
    assert_success
    assert_equal "$(sort <<< "$output")" "$(printf "$QUADLET_DIR/%s\n" mongodb.container \
        mongodb.network mongodb.volume webui.container webui.network webui.volume | sort)"
}

@test "podman: the removed stacks' quadlets are leftovers without the marker" {
    podman_host
    local file line expected=""
    # As they were shipped, before quadlets carried the marker.
    while read -r file line; do
        user_quadlet "$file" '[Unit]' "$line"
        expected+="$QUADLET_DIR/$file"$'\n'
        run lib leftover_definitions
        assert_output_contains "$QUADLET_DIR/$file"
    done <<'END'
jupyterhub.container Description=JupyterLab Notebook Server
jupyterhub.network NetworkName=jupyterhub
jupyterhub.volume VolumeName=jupyterhub-data
mongodb.container Description=MongoDB 8.0 Document Database
mongodb.network NetworkName=mongodb
mongodb.volume VolumeName=mongodb-data
ollama-gpu.container Description=Ollama LLM Server (NVIDIA GPU)
ollama.network NetworkName=ollama
ollama.volume VolumeName=ollama-data
python.container Description=Python Backend Application Server
python.network NetworkName=python
python.volume VolumeName=python-app
caddy.container Description=Caddy Reverse Proxy
caddy.volume VolumeName=caddy-config
nginx.container Description=Nginx Reverse Proxy
nginx.volume VolumeName=nginx-config
node.container Description=Node.js 24 Application Server
node.volume VolumeName=node-app
webserver.network NetworkName=webserver
END
    run lib leftover_definitions
    assert_equal "$(sort <<< "$output")" "$(sort <<< "${expected%$'\n'}")"
    # JupyterHub was once described differently. ailab-ollama.container is the LLM
    # stack's now, so an old copy of it isn't a leftover.
    rm -f "${QUADLET_DIR:?}"/*
    user_quadlet ailab-ollama.container 'Description=Ollama LLM Server (CPU)'
    user_quadlet jupyterhub.container 'Description=JupyterHub Multi-User Notebook Server'
    run lib leftover_definitions
    assert_output "$QUADLET_DIR/jupyterhub.container"
}

@test "podman: a removed stack's file name alone doesn't make a leftover" {
    podman_host
    user_quadlet mongodb.container '[Unit]' 'Description=My Mongo' '[Container]' 'ContainerName=mongodb'
    user_quadlet mongodb.volume '[Volume]' 'VolumeName=my-models'
    user_quadlet mongodb.network '[Network]' 'NetworkName=mongodb-lan'
    user_quadlet node.container '[Unit]' 'Description=Node.js 24 Application Server (mine)'
    user_quadlet python.container '[Unit]' '# Description=Python Backend Application Server'
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "podman: a copy of a lab quadlet under another name is the user's" {
    podman_host
    cp "$REPO_ROOT/quadlets/postgres/ailab-postgres.container" "$QUADLET_DIR/my-database.container"
    user_quadlet mine.volume '# Managed by ai-engineering-lab: mongodb.volume' 'VolumeName=mongodb-data'
    run lib leftover_definitions
    assert_success
    assert_output ""
}

@test "podman: a dropped stack's deployed quadlets are leftovers" {
    podman_host
    run lib 'STACK_ORDER=(postgres object-storage llm jupyter langfuse pipelines monitoring monitoring-agent); leftover_definitions'
    assert_success
    local f expected=""
    for f in "$REPO_ROOT"/quadlets/dashboard/*; do expected+="$QUADLET_DIR/${f##*/}"$'\n'; done
    assert_equal "$(sort <<< "$output")" "$(sort <<< "${expected%$'\n'}")"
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
    assert_output_contains "$HOME/.config/containers/systemd/mongodb.container"
}

@test "docker: compose folders that aren't stacks are leftovers" {
    docker_host
    old_compose
    touch "$(compose_dir)/a-file"
    run lib leftover_definitions
    assert_success
    assert_output "$(compose_dir)/mongodb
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
    assert_output "DEFS mongodb.container
DEFS webui.container
DEFS mongodb.volume
DEFS webui.volume
DEFS mongodb.network
DEFS webui.network
UNITS mongodb.service
UNITS webui.service
UNITS mongodb-volume.service
UNITS webui-volume.service
UNITS mongodb-network.service
UNITS webui-network.service
CONTAINERS mongodb
CONTAINERS systemd-webui
NETWORKS mongodb-net
NETWORKS systemd-webui
VOLUMES mongodb-data
VOLUMES systemd-webui
FILES mongodb.yml"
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
    assert_output_contains "UNITS mongodb.service"
}

@test "a volume a leftover container mounts is collected, once" {
    podman_host
    fake_world podman
    old_quadlets
    exists container mongodb mongodb-data models
    exists container systemd-webui models
    exists volume mongodb-data
    exists volume models
    run collect
    assert_success
    assert_equal "$(grep '^VOLUMES' <<< "$output")" "VOLUMES mongodb-data
VOLUMES models"
}

@test "docker: collects what carries a leftover project's label" {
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
        in_project mongodb containers mongodb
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
    assert_output_contains "Definition      $QUADLET_DIR/mongodb.container"
    assert_output_contains "Service         mongodb.service"
    assert_output_contains "Container       mongodb"
    assert_output_contains "Network         mongodb-net"
    assert_output_contains "Config file     $QUADLET_DIR/mongodb.yml"
    assert_output_contains "Volume (data)   mongodb-data  (asked separately)"
}

# Old definitions that name, and containers that mount, what the current
# stacks use.
@test "what a current stack uses is never collected" {
    local rt kind name stem
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        "${rt}_host"
        fake_world "$rt"
        local -a mounts=()
        while read -r kind name; do
            exists "$kind" "$name"
            stem="old-$kind-$name"
            case "$kind" in
                container)
                    quadlet "$stem.container" '[Container]' "ContainerName=$name"
                    in_project old containers "$name" ;;
                volume)
                    mounts+=("$name")
                    quadlet "$stem.volume" '[Volume]' "VolumeName=$name"
                    in_project old volumes "$name" ;;
                network)
                    quadlet "$stem.network" '[Network]' "NetworkName=$name"
                    in_project old networks "$name" ;;
            esac
        done < <(lib 'for s in "${STACK_ORDER[@]}"; do
            for x in ${STACK_SERVICES[$s]//,/ }; do echo "container ${x%.service}"; done
            for x in ${STACK_VOLUMES[$s]//,/ }; do echo "volume $x"; done
            for x in ${STACK_QUADLETS[$s]//,/ }; do
                case "$x" in *.network) echo "network ${x%.network}" ;; esac
            done
        done')
        [ ${#mounts[@]} -gt 0 ]
        quadlet gone.container '[Container]' 'ContainerName=gone'
        mkdir -p "$(compose_dir)/old"
        in_project old containers gone
        exists container gone "${mounts[@]}" gone-data
        exists volume gone-data
        run collect
        assert_success
        assert_equal "$rt: $(grep -E '^(CONTAINERS|NETWORKS|VOLUMES)' <<< "$output")" \
            "$rt: CONTAINERS gone
VOLUMES gone-data"
    done
}

@test "podman: an old file name can't stop a current stack's unit" {
    podman_host
    fake_world podman
    quadlet ailab-postgres-network.container '[Container]'
    quadlet ailab-postgres-data-volume.container '[Container]'
    quadlet gone.container '[Container]'
    run collect
    assert_equal "$(grep '^UNITS' <<< "$output")" "UNITS gone.service"
}

@test "podman: what the user's quadlets name or mount is never collected" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    local mount='Volume=%h/.config/containers/systemd'
    user_quadlet mine.container '[Container]' 'ContainerName=mongodb' \
        "$mount/mongodb.yml:/etc/mine.yml:ro"
    user_quadlet mine.volume '[Volume]' 'VolumeName=mongodb-data'
    user_quadlet mine.network '[Network]' 'NetworkName=mongodb-net'
    run collect
    assert_success
    assert_equal "$(grep -E '^(CONTAINERS|NETWORKS|VOLUMES|FILES)' <<< "$output")" \
        "CONTAINERS systemd-webui
NETWORKS systemd-webui
VOLUMES systemd-webui"
    refute_output_contains "mine"
}

# ── Removing ──────────────────────────────────────────────────

@test "podman: removal stops units, then removes containers and networks" {
    podman_host
    fake_world podman
    old_quadlets
    everything_exists
    run lib 'collect_leftovers; : > "$STUB_LOG"; remove_leftovers'
    assert_success
    assert_equal "$(cat "$STUB_LOG")" "systemctl --user stop mongodb.service
systemctl --user stop webui.service
systemctl --user stop mongodb-volume.service
systemctl --user stop webui-volume.service
systemctl --user stop mongodb-network.service
systemctl --user stop webui-network.service
podman rm -f mongodb
podman rm -f systemd-webui
podman network rm mongodb-net
podman network rm systemd-webui
systemctl --user daemon-reload
systemctl --user reset-failed
podman rmi example"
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

@test "removal never removes a volume" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        "${rt}_host"
        fake_world "$rt"
        old_quadlets
        old_compose
        everything_exists
        in_project mongodb volumes mongodb-data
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
    assert_called "podman run --rm --pull=never -v one:/v:ro docker.io/library/alpine:3.24.4 du -sh /v"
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

# ── What removal must never touch ─────────────────────────────

@test "volumes are still asked about when the helper image is absent" {
    use_runtime podman
    # --pull=never fails when the image isn't present.
    fake_runtime podman "" '[ "$1" != run ] || exit 125'
    run ask_shown n
    assert_success
    assert_output_contains "ASK: Delete volume one?"
    assert_output_contains "ASK: Delete volume two?"
}

@test "a quadlet the user wrote isn't a leftover" {
    podman_host
    user_quadlet my-app.container '[Container]' 'ContainerName=my-app' 'Image=example'
    run lib leftover_definitions
    assert_output ""
}

@test "a volume an installed stack uses isn't a leftover" {
    podman_host
    fake_world podman
    old_quadlets
    exists container mongodb ailab-postgres-data
    exists volume ailab-postgres-data
    run collect
    refute_output_contains "VOLUMES ailab-postgres-data"
}

@test "an installed stack's container and network aren't leftovers" {
    podman_host
    fake_world podman
    quadlet postgres-old.container '[Container]' 'ContainerName=ailab-postgres'
    quadlet postgres-old.network '[Network]' 'NetworkName=ailab-postgres'
    exists container ailab-postgres
    exists network ailab-postgres
    run collect
    refute_output_contains "CONTAINERS ailab-postgres"
    refute_output_contains "NETWORKS ailab-postgres"
}

@test ".env and the lab's config are never leftover files" {
    podman_host
    fake_world podman
    local mount='Volume=%h/.config/containers/systemd'
    quadlet old.container '[Container]' "$mount/.env:/app/.env:ro" \
        "$mount/.ai-engineering-lab.conf:/app/lab.conf:ro" \
        "$mount/.env.bak:/app/old.env:ro"
    touch "$QUADLET_DIR/.env.bak"
    run collect
    assert_output_contains "DEFS old.container"
    refute_output_contains "FILES .env"
    refute_output_contains "FILES "
}
