#!/usr/bin/env bats
# Stack data consistency: the arrays in lib-ai-engineering-lab.sh, quadlets/,
# compose/ and configs/ describe the same stacks. Nothing is faked: these tests
# read the repo's own files.

load ../helpers

setup() { sandbox_setup; }

# ── The library's arrays ──────────────────────────────────────

# Load the stack arrays into this shell as <podman|docker> sees them.
load_stacks() {
    local dump
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    dump=$(lib 'act_as_runtime "$1"
        declare -p STACK_ORDER STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES \
            STACK_QUADLETS STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS \
            STACK_CONFIG_FILES STACK_RUNTIMES SERVICE_INFO SERVICE_UFW_PORTS \
            STACK_OPTIONAL_CONTAINERS SERVICE_UFW_EXEMPT' "$1") || return 1
    # -g: without it the arrays would be local to this function.
    # shellcheck disable=SC2001  # sed anchors at every line
    eval "$(sed 's/^declare -\([aA]\)/declare -g\1/' <<< "$dump")"
}

# One line per item of a comma-separated value.
items() { if [ -n "$1" ]; then tr ',' '\n' <<< "$1"; fi; }
# Non-empty lines, sorted, to compare lists as sets (duplicates are kept).
sorted() { sed '/^$/d' | sort; }
# The names of everything in a directory, sorted.
names_in() { find "$1" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort; }
service_stems() { items "${STACK_SERVICES[$1]}" | sed 's/\.service$//' | sorted; }
service_port_of() { cut -d: -f2 <<< "${SERVICE_INFO[$1.service]}"; }
# listed <stack> container|volume|network — the stack's quadlets of that kind.
listed() { items "${STACK_QUADLETS[$1]}" | sed -n "/\.$2\$/p"; }

# ── Quadlets ──────────────────────────────────────────────────

quadlet() { echo "$REPO_ROOT/quadlets/$1/$2"; }
qvals() { sed -n "s/^$2=//p" "$1"; }
# quadlet_values <stack> <kind> <Key> — that key in every quadlet of a kind.
quadlet_values() {
    local f
    for f in $(listed "$1" "$2"); do qvals "$(quadlet "$1" "$f")" "$3"; done
}
# "<source> <target> <ro|rw>" per mount. A .volume source becomes its volume's
# name, and a file in the quadlet dir becomes ./<name>, as compose writes it.
quadlet_mounts() {
    local file="$1" src dst opts mode
    qvals "$file" Volume | while IFS=: read -r src dst opts; do
        if [[ "$src" == *.volume ]]; then src=$(qvals "$(dirname "$file")/$src" VolumeName); fi
        if [[ "$src" == "%h/.config/containers/systemd/"* ]]; then src="./${src##*/}"; fi
        # The agent's textfile directory is a setting in compose (.env).
        # shellcheck disable=SC2016  # a literal ${...}, as compose spells it
        if [[ "$src" == "%h/.config/ai-engineering-lab/agent/textfile" ]]; then src='${AILAB_AGENT_TEXTFILE_DIR-./textfile}'; fi
        mode=rw
        if [[ ",$opts," == *,ro,* ]]; then mode=ro; fi
        echo "$src $dst $mode"
    done
}

# ── Compose files ─────────────────────────────────────────────
# A small reader for the layout these files use (two-space indents, block
# style); the test image has no YAML parser.

# COMPOSE_NAME picks an override file (compose.gpu.yaml, ...) instead.
compose_file() { echo "$REPO_ROOT/compose/$1/${COMPOSE_NAME:-compose.yaml}"; }

compose_services() {
    awk '/^[^ #]/ { top = $1; next }
         top == "services:" && /^  [^ #]/ { sub(/:.*/, "", $1); print $1 }' "$(compose_file "$1")"
}

# compose_field <stack> <service> <key> — the key's inline value, or the lines
# indented under it, trimmed.
compose_field() {
    awk -v s="$2" -v k="$3" '
        /^[^ #]/ { top = $1; svc = ""; on = 0; next }
        top != "services:" { next }
        /^  [^ #]/ { svc = $1; sub(/:.*/, "", svc); on = 0; next }
        svc != s { next }
        /^    [^ #]/ {
            on = 0
            if (index($0, "    " k ":") == 1) {
                on = 1
                v = substr($0, length(k) + 6); sub(/^[ \t]+/, "", v)
                if (v != "") print v
            }
            next
        }
        on && !/^[ \t]*(#|$)/ { sub(/^[ \t]+/, ""); print }
    ' "$(compose_file "$1")"
}

# A list field's items without the dash and quotes.
compose_list() { compose_field "$@" | sed 's/^- //; s/^"\(.*\)"$/\1/'; }

# compose_declared <stack> volumes|networks — "<key> <name>" per declaration.
compose_declared() {
    awk -v t="$2:" '
        /^[^ #]/ { top = $1; next }
        top != t { next }
        /^  [^ #]/ { key = $1; sub(/:.*/, "", key) }
        /^    name:/ { print key, $2 }
    ' "$(compose_file "$1")"
}

compose_mounts() {
    local src dst opts mode
    compose_list "$1" "$2" volumes | while IFS=: read -r src dst opts; do
        mode=rw
        if [[ ",$opts," == *,ro,* ]]; then mode=ro; fi
        echo "$src $dst $mode"
    done
}

# "<stack> <service>" for every container both runtimes define.
shared_services() {
    local stack svc
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(compose_services "$stack"); do
            if [ -f "$(quadlet "$stack" "$svc.container")" ]; then echo "$stack $svc"; fi
        done
    done
}

# each_shared <function> — call it with <stack> <service> <quadlet file>.
each_shared() {
    local stack svc count=0
    load_stacks podman
    while read -r stack svc; do
        "$1" "$stack" "$svc" "$(quadlet "$stack" "$svc.container")"
        count=$((count + 1))
    done < <(shared_services)
    [ "$count" -ge "${#STACK_ORDER[@]}" ] || _fail "only $count shared services found"
}

# ── The arrays themselves ─────────────────────────────────────

@test "every stack has an entry in every required array" {
    local rt stack array
    for rt in podman docker; do
        load_stacks "$rt"
        [ "${#STACK_ORDER[@]}" -gt 0 ]
        for stack in "${STACK_ORDER[@]}"; do
            for array in STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES STACK_QUADLETS \
                STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS; do
                local -n ref="$array"
                [ -n "${ref[$stack]:-}" ] || _fail "$rt: ${array}[$stack] is missing"
                unset -n ref
            done
        done
    done
}

@test "no array has an entry for a stack outside STACK_ORDER" {
    local array key
    load_stacks podman
    assert_equal "$(printf '%s\n' "${STACK_ORDER[@]}" | sort | uniq -d)" ""
    for array in STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES STACK_QUADLETS \
        STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS STACK_CONFIG_FILES STACK_RUNTIMES; do
        local -n ref="$array"
        for key in "${!ref[@]}"; do
            [[ " ${STACK_ORDER[*]} " == *" $key "* ]] || _fail "$array has unknown stack $key"
        done
        unset -n ref
    done
}

@test "every service has well-formed SERVICE_INFO and belongs to one stack" {
    local rt stack svc all=""
    for rt in podman docker; do
        load_stacks "$rt"
        local services=""
        for stack in "${STACK_ORDER[@]}"; do
            services+="$(items "${STACK_SERVICES[$stack]}")"$'\n'
        done
        assert_equal "$rt: $(sorted <<< "$services" | uniq -d)" "$rt: "
        for svc in $services; do
            # A port goes with tcp or http; internal services have neither.
            [[ "${SERVICE_INFO[$svc]:-}" =~ ^[^:]+:([0-9]+:(tcp|http)|:none)$ ]] \
                || _fail "$rt: bad SERVICE_INFO for $svc: '${SERVICE_INFO[$svc]:-}'"
        done
        all+="$services"
    done
    assert_equal "$(sorted <<< "$all" | uniq)" "$(printf '%s\n' "${!SERVICE_INFO[@]}" | sort)"
}

# ── Files on disk ─────────────────────────────────────────────

@test "listed quadlets, compose files, config files and install scripts exist" {
    local stack f
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        for f in $(items "${STACK_QUADLETS[$stack]}"); do
            [ -f "$(quadlet "$stack" "$f")" ] || _fail "missing quadlets/$stack/$f"
        done
        for f in $(items "${STACK_CONFIG_FILES[$stack]:-}"); do
            [ -f "$REPO_ROOT/configs/$stack/$f" ] || _fail "missing configs/$stack/$f"
        done
        [ -f "$(compose_file "$stack")" ] || _fail "missing compose/$stack/compose.yaml"
        [ -x "$REPO_ROOT/scripts/${STACK_SCRIPTS[$stack]}" ] \
            || _fail "scripts/${STACK_SCRIPTS[$stack]} is missing or not executable"
    done
}

@test "quadlets/ holds only listed files" {
    local stack
    load_stacks podman
    assert_equal "$(names_in "$REPO_ROOT/quadlets")" "$(printf '%s\n' shared "${STACK_ORDER[@]}" | sort)"
    assert_equal "$(names_in "$REPO_ROOT/quadlets/shared")" ailab-net.network
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(names_in "$REPO_ROOT/quadlets/$stack")" \
            "$stack: $(items "${STACK_QUADLETS[$stack]}" | sorted)"
    done
}

# leftover_definitions only knows a dropped stack's quadlets by this line.
@test "every quadlet starts with the lab's marker and its own name" {
    local f
    for f in "$REPO_ROOT"/quadlets/*/*; do
        assert_equal "$(head -n 1 "$f")" "# Managed by ai-engineering-lab: ${f##*/}"
    done
}

@test "compose/ has one directory per stack, and each project is named after it" {
    local stack
    load_stacks docker
    assert_equal "$(names_in "$REPO_ROOT/compose")" "$(printf '%s\n' "${STACK_ORDER[@]}" | sort)"
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$(sed -n 's/^name: //p' "$(compose_file "$stack")")" "$stack"
    done
}

@test "a stack with config files has no unlisted ones" {
    local stack f base
    load_stacks podman
    for stack in "${!STACK_CONFIG_FILES[@]}"; do
        for f in $(names_in "$REPO_ROOT/configs/$stack"); do
            # <name>.docker.<ext> replaces <name>.<ext> under Docker.
            base="${f/.docker./.}"
            [[ ",${STACK_CONFIG_FILES[$stack]}," == *",$base,"* ]] \
                || _fail "configs/$stack/$f isn't in STACK_CONFIG_FILES"
        done
    done
}

@test "the config files a stack mounts are its STACK_CONFIG_FILES" {
    local stack f svc mounted
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        mounted=$(for f in $(listed "$stack" container); do
            quadlet_mounts "$(quadlet "$stack" "$f")"
        done | sed -n 's|^\./\([^ ]*\) .*|\1|p' | sorted)
        # An environment file other than .env is a config file too.
        mounted=$({ echo "$mounted"; for f in $(listed "$stack" container); do
            qvals "$(quadlet "$stack" "$f")" EnvironmentFile | sed 's|.*/||'
        done | grep -vx '\.env' | sort -u; } | sed '/^$/d' | sorted)
        assert_equal "podman $stack: $mounted" \
            "podman $stack: $(items "${STACK_CONFIG_FILES[$stack]:-}" | sorted)"

        # Override files count too: the Forgejo runner is only in
        # compose.runner.yaml (the compose.gpu.yaml files mount no config).
        mounted=$(for f in "$REPO_ROOT/compose/$stack"/compose*.yaml; do
            for svc in $(COMPOSE_NAME="${f##*/}" compose_services "$stack"); do
                COMPOSE_NAME="${f##*/}" compose_mounts "$stack" "$svc"
            done
        done | sed -n 's|^\./\([^ ]*\) .*|\1|p' | sort -u | sorted)
        mounted=$({ echo "$mounted"; for f in "$REPO_ROOT/compose/$stack"/compose*.yaml; do
            for svc in $(COMPOSE_NAME="${f##*/}" compose_services "$stack"); do
                COMPOSE_NAME="${f##*/}" compose_field "$stack" "$svc" env_file | sed -n 's/^- path: //p'
            done
        done | grep -vx '\.env' | sort -u; } | sed '/^$/d' | sorted)
        assert_equal "docker $stack: $mounted" \
            "docker $stack: $(items "${STACK_CONFIG_FILES[$stack]:-}" | sorted)"
    done
}

# ── Containers, images, volumes and networks ──────────────────

@test "each Podman service is a container quadlet with the same name" {
    local stack f
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(listed "$stack" container | sed 's/\.container$//' | sorted)" \
            "$stack: $({ service_stems "$stack"; items "${STACK_OPTIONAL_CONTAINERS[$stack]:-}"; } | sorted)"
        for f in $(listed "$stack" container); do
            assert_equal "$(qvals "$(quadlet "$stack" "$f")" ContainerName)" "${f%.container}"
        done
    done
}

@test "each Docker service is a compose service with the same container name" {
    local stack svc
    load_stacks docker
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(compose_services "$stack" | sorted)" "$stack: $(service_stems "$stack")"
        for svc in $(compose_services "$stack"); do
            assert_equal "$(compose_field "$stack" "$svc" container_name)" "$svc"
        done
    done
}

@test "quadlet images are the Podman STACK_IMAGES" {
    local stack
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(for f in $(listed "$stack" container); do
            [[ ",${STACK_OPTIONAL_CONTAINERS[$stack]:-}," == *",${f%.container},"* ]] || qvals "$(quadlet "$stack" "$f")" Image
        done | sorted | uniq)" \
            "$stack: $(items "${STACK_IMAGES[$stack]}" | sorted)"
    done
}

@test "compose images are the Docker STACK_IMAGES" {
    local stack svc
    load_stacks docker
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(for svc in $(compose_services "$stack"); do
            compose_field "$stack" "$svc" image
        done | sorted | uniq)" "$stack: $(items "${STACK_IMAGES[$stack]}" | sorted)"
    done
}

@test "stack images name their registry and a fixed tag" {
    local rt stack image
    for rt in podman docker; do
        load_stacks "$rt"
        for stack in "${STACK_ORDER[@]}"; do
            for image in $(items "${STACK_IMAGES[$stack]}"); do
                [[ "$image" == localhost/ailab-* ]] && continue
                [[ "$image" =~ ^[a-z0-9.-]+\.[a-z]+/[a-z0-9./_-]+:[A-Za-z0-9._-]+$ ]] \
                    || _fail "$image isn't <registry>/<name>:<tag>"
                [[ "$image" != *:latest ]] || _fail "$image isn't pinned"
            done
        done
    done
}

@test "volume quadlets create exactly STACK_VOLUMES" {
    local stack
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(quadlet_values "$stack" volume VolumeName | sorted)" \
            "$stack: $(items "${STACK_VOLUMES[$stack]}" | sorted)"
    done
}

@test "compose files declare exactly STACK_VOLUMES, each under its own name" {
    local stack
    load_stacks docker
    for stack in "${STACK_ORDER[@]}"; do
        # compose_mounts compares mounts by key, so key and name must agree.
        assert_equal "$stack: $(compose_declared "$stack" volumes | sorted)" \
            "$stack: $(items "${STACK_VOLUMES[$stack]}" | sed 's/.*/& &/' | sorted)"
    done
}

@test "containers use every listed volume and network quadlet, and no others" {
    local stack
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(quadlet_values "$stack" container Volume \
            | cut -d: -f1 | sed -n '/\.volume$/p' | sorted | uniq)" \
            "$stack: $(listed "$stack" volume | sorted)"
        assert_equal "$stack: $(quadlet_values "$stack" container Network | grep -vx ailab-net.network | sorted | uniq)" \
            "$stack: $(listed "$stack" network | sorted)"
    done
}

# destroy_stack derives a network's name from its file name.
@test "each network quadlet is named after its file" {
    local stack f
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        for f in $(listed "$stack" network); do
            assert_equal "$(qvals "$(quadlet "$stack" "$f")" NetworkName)" "${f%.network}"
        done
    done
}

@test "compose networks have the quadlets' network names" {
    local stack
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(compose_declared "$stack" networks)" \
            "$stack: default $(quadlet_values "$stack" network NetworkName)"$'\n'"lab ailab-net"
    done
}

# compose_own_networks <stack> — the `name:` of every non-external network in
# the stack's compose*.yaml files, sorted, one per line.
compose_own_networks() {
    local f
    for f in "$REPO_ROOT/compose/$1"/compose*.yaml; do
        awk '
            function flush() { if (key != "" && name != "" && !ext) print name; key = ""; name = ""; ext = 0 }
            /^[^ #]/ { flush(); top = $1; next }
            top != "networks:" { next }
            /^  [^ #]/ { flush(); key = $1; sub(/:.*/, "", key); next }
            /^    name:/ { name = $2; gsub(/["\047]/, "", name) }
            /^    external:/ { if ($2 == "true") ext = 1 }
            END { flush() }
        ' "$f"
    done | sorted | uniq
}

# stack_networks_of <stack> — STACK_NETWORKS[<stack>], one name per line.
stack_networks_of() {
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    lib '[ "${STACK_NETWORKS[$1]+set}" = set ] || { echo "STACK_NETWORKS[$1] is not set" >&2; exit 3; }
        echo "${STACK_NETWORKS[$1]}"' "$1" | tr ',' '\n' | sorted
}

@test "the compose parser finds each stack's own network" {
    assert_equal "$(compose_own_networks postgres)" ailab-postgres
    assert_equal "$(compose_own_networks monitoring-agent)" ailab-agent
}

@test "STACK_NETWORKS holds postgres's own network" {
    assert_equal "$(stack_networks_of postgres)" ailab-postgres
}

@test "STACK_NETWORKS lists exactly the non-external compose networks of every stack" {
    local stack stack_list expected actual
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    stack_list=$(lib 'printf "%s\n" "${STACK_ORDER[@]}"')
    [ -n "$stack_list" ]
    while read -r stack; do
        expected=$(compose_own_networks "$stack")
        actual=$(stack_networks_of "$stack") || _fail "$stack: STACK_NETWORKS has no key"
        [ "$actual" = "$expected" ] ||
            _fail "$stack: STACK_NETWORKS=[$(tr '\n' , <<< "$actual")] compose=[$(tr '\n' , <<< "$expected")]"
    done <<< "$stack_list"
}

@test "no STACK_NETWORKS entry names the shared network" {
    local out
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    out=$(lib 'for s in "${!STACK_NETWORKS[@]}"; do
            case ",${STACK_NETWORKS[$s]}," in *,ailab-net,*) echo "$s: ${STACK_NETWORKS[$s]}" ;; esac
        done
        [ "${#STACK_NETWORKS[@]}" -gt 0 ] || echo "STACK_NETWORKS is empty"')
    [ -z "$out" ] || _fail "shared network listed:" "$out"
}

# ── Quadlet and compose definitions of the same container ─────

same_image() {
    assert_equal "$2: $(compose_field "$1" "$2" image)" "$2: $(qvals "$3" Image)"
}
same_ports() {
    assert_equal "$2: $(compose_list "$1" "$2" ports | sorted)" "$2: $(qvals "$3" PublishPort | sorted)"
}
same_mounts() {
    assert_equal "$2: $(compose_mounts "$1" "$2" | sorted)" "$2: $(quadlet_mounts "$3" | sorted)"
}
same_environment() {
    assert_equal "$2: $(compose_field "$1" "$2" environment | sed 's/: /=/; s/="\(.*\)"$/=\1/' | sorted)" \
        "$2: $(qvals "$3" Environment | sorted)"
    assert_equal "$2: $(compose_field "$1" "$2" env_file | sed -n 's/^- path: //p')" \
        "$2: $(qvals "$3" EnvironmentFile | sed 's|.*/||')"
}
same_healthcheck() {
    local cmd
    cmd=$(qvals "$3" HealthCmd)
    if [ -z "$cmd" ]; then
        # Images with no shell or health-check tool have none in either runtime.
        [ -z "$(compose_field "$1" "$2" healthcheck)" ] || _fail "$2 has a compose health check but no quadlet one"
        return 0
    fi
    if [[ "$cmd" == \[* ]]; then
        # A JSON array runs without a shell (images that have none): the compose
        # form is ["CMD", ...] with the same words.
        assert_equal "$2: $(compose_field "$1" "$2" healthcheck \
            | sed -n 's/^test: \["CMD", \(.*\)\]$/\1/p')" "$2: $(sed 's/","/", "/g; s/^\[//; s/\]$//' <<< "$cmd")"
        return 0
    fi
    assert_equal "$2: $(compose_field "$1" "$2" healthcheck \
        | sed -n 's/^test: \["CMD-SHELL", "\(.*\)"\]$/\1/p')" "$2: $cmd"
}
same_memory_limit() {
    local limit
    limit=$(qvals "$3" PodmanArgs | sed -n 's/.*--memory=\([^ ]*\).*/\1/p')
    [ -n "$limit" ] || _fail "$2 has no memory limit"
    assert_equal "$2: $(compose_field "$1" "$2" mem_limit)" "$2: $limit"
}
same_command_and_hosts() {
    assert_equal "$2: $(compose_list "$1" "$2" command | paste -sd' ' -)" "$2: $(qvals "$3" Exec)"
    assert_equal "$2: $(compose_list "$1" "$2" extra_hosts)" \
        "$2: $(qvals "$3" PodmanArgs | sed -n 's/.*--add-host=\([^ ]*\).*/\1/p')"
}

@test "quadlet and compose agree on images" { each_shared same_image; }
@test "quadlet and compose agree on published ports" { each_shared same_ports; }
@test "quadlet and compose agree on mounts" { each_shared same_mounts; }
@test "quadlet and compose agree on environment" { each_shared same_environment; }
@test "quadlet and compose agree on health checks" { each_shared same_healthcheck; }
@test "quadlet and compose agree on memory limits" { each_shared same_memory_limit; }
@test "quadlet and compose agree on commands and extra hosts" { each_shared same_command_and_hosts; }

# ── Ports ─────────────────────────────────────────────────────

@test "Podman publishes each service on its SERVICE_INFO port" {
    local stack svc
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(service_stems "$stack"); do
            assert_equal "$svc: $(qvals "$(quadlet "$stack" "$svc.container")" PublishPort | head -n1 | cut -d: -f1)" \
                "$svc: $(service_port_of "$svc")"
        done
    done
}

@test "Docker publishes each service on its SERVICE_INFO port" {
    local stack svc
    load_stacks docker
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(service_stems "$stack"); do
            assert_equal "$svc: $(compose_list "$stack" "$svc" ports | head -n1 | cut -d: -f1)" \
                "$svc: $(service_port_of "$svc")"
        done
    done
}

@test "UFW rules cover exactly the services with a port" {
    local svc port expected rule
    load_stacks podman
    for svc in "${!SERVICE_INFO[@]}"; do
        port=$(service_port_of "${svc%.service}")
        expected="${port:+$port/tcp}"
        [[ " ${SERVICE_UFW_EXEMPT[*]} " != *" $svc "* ]] || expected=""
        rule="${SERVICE_UFW_PORTS[$svc]:-}"
        # More published ports may follow the service's own (6333,6334/tcp).
        [ -z "$expected" ] || [[ ! "$rule" =~ ^$port(,[0-9]+)+/tcp$ ]] || rule="$port/tcp"
        assert_equal "$svc: $rule" "$svc: $expected"
    done
    for svc in "${!SERVICE_UFW_PORTS[@]}"; do
        [ -n "${SERVICE_INFO[$svc]:-}" ] || _fail "UFW rule for unknown service $svc"
    done
}

@test "a UFW rule opens only ports its service publishes" {
    local stack svc rule p published ports
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(service_stems "$stack"); do
            rule="${SERVICE_UFW_PORTS[$svc.service]:-}"
            [ -n "$rule" ] || continue
            published=$(qvals "$(quadlet "$stack" "$svc.container")" PublishPort | cut -d: -f1)
            IFS=',' read -ra ports <<< "${rule%/tcp}"
            for p in "${ports[@]}"; do
                grep -qx "$p" <<< "$published" || _fail "$svc: UFW opens $p, which it doesn't publish"
            done
        done
    done
}

# ── Config files that name services and ports ─────────────────


# ── Monitoring: logs and per-server stacks ────────────────────

@test "every compose service logs to the journal, where the agent reads it" {
    local stack svc
    load_stacks docker
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(compose_services "$stack"); do
            assert_equal "$stack $svc: $(compose_field "$stack" "$svc" logging | tr -d ' \n')" \
                "$stack $svc: driver:journald"
        done
    done
}

# The one exception is the Forgejo Actions runner, which starts a container
# per job through the engine. It runs only where the engine is rootless, gets
# the socket of the user who runs the lab, and never passes it on to jobs
# (forgejo.bats checks the jobs' settings).
SOCKET_EXEMPT="ailab-forgejo-runner"
SOCKET_PATTERN='docker\.sock|podman\.sock|/var/run/docker|/run/podman'

@test "no container mounts a container runtime socket" {
    local f
    for f in "$REPO_ROOT"/quadlets/*/*.container "$REPO_ROOT"/compose/*/*.yaml; do
        # Checked by name below; the file holds nothing else.
        case "${f##*/}" in "$SOCKET_EXEMPT.container" | compose.runner.yaml) continue ;; esac
        if grep -E "$SOCKET_PATTERN" "$f" | grep -vq '^ *#'; then
            _fail "$f mounts a runtime socket"
        fi
    done
}

@test "the Forgejo runner gets only the user's own socket, and is the only container there" {
    local f="$REPO_ROOT/quadlets/forgejo/$SOCKET_EXEMPT.container" src
    local c="$REPO_ROOT/compose/forgejo/compose.runner.yaml"
    assert_equal "$(qvals "$f" ContainerName)" "$SOCKET_EXEMPT"
    assert_equal "$(COMPOSE_NAME=compose.runner.yaml compose_services forgejo)" "$SOCKET_EXEMPT"
    # The host side of every socket mount is the user's runtime directory:
    # never root's daemon (/var/run/docker.sock, /run/docker.sock).
    while IFS=: read -r src _; do
        [[ "$src" =~ $SOCKET_PATTERN ]] || continue
        [[ "$src" == "%t/"* ]] || _fail "podman: runner socket from $src"
    done < <(qvals "$f" Volume)
    while IFS=: read -r src _; do
        [[ "$src" =~ $SOCKET_PATTERN ]] || continue
        # shellcheck disable=SC2016  # a literal ${...}, as compose spells it
        [[ "$src" == '${XDG_RUNTIME_DIR'* ]] || _fail "docker: runner socket from $src"
    done < <(COMPOSE_NAME=compose.runner.yaml compose_list forgejo "$SOCKET_EXEMPT" volumes)
    for src in /var/run/docker.sock /run/docker.sock; do
        ! grep -v '^ *#' "$f" "$c" | grep -E "(=|- )$src:" || _fail "the runner mounts $src"
    done
}

@test "the agent is per-server: never placed, always local, left out of the placement lists" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'stack_per_server monitoring-agent && ! stack_per_server monitoring && echo yes
        load_config() { DEPLOYMENT_MODE=multi; THIS_SERVER=a; STACK_SERVER=([monitoring]=b); }
        is_local_stack monitoring-agent && echo local
        ! is_local_stack monitoring && echo remote
        echo "${PLACEABLE_STACKS[*]}"'
    assert_success
    assert_output_contains "yes"
    assert_output_contains "local"
    assert_output_contains "remote"
    refute_output_contains "monitoring-agent"$'\n'
    assert_output_contains "dashboard monitoring"
}

@test "monitoring places ports for every other server's agent and Loki" {
    run lib 'SERVER_NAMES=(a b c); STACK_SERVER=([monitoring]=a); cross_monitoring_ports'
    assert_success
    assert_output "b a 9100
b a 9180
a b 3100
c a 9100
c a 9180
a c 3100"
}

@test "Prometheus targets: this server by container name, others by address, GPU where there is one" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'load_config() { DEPLOYMENT_MODE=multi; THIS_SERVER=a; SERVER_NAMES=(a b); SERVER_ADDR=([a]=10.0.0.1 [b]=10.0.0.2); }
        gpu_ready() { return 1; }; get_env_value() { echo b; }
        d=$(mktemp -d); write_monitoring_targets "$d"; cat "$d/prometheus-agents.json"'
    assert_success
    assert_output_contains '"targets":["ailab-node-exporter:9100"],"labels":{"server":"a","agent":"node"}'
    assert_output_contains '"targets":["10.0.0.2:9180"],"labels":{"server":"b","agent":"cadvisor"}'
    assert_output_contains '"targets":["10.0.0.2:9835"],"labels":{"server":"b","agent":"gpu"}'
    refute_output_contains 'ailab-gpu-exporter'
}

# ── Langfuse ──────────────────────────────────────────────────

@test "langfuse.env is made from .env, kept private, and empty before setup" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'load_config() { :; }
        lab_endpoint() { echo "pg:5432"; }
        d=$(mktemp -d)
        write_langfuse_env "$d"; [ ! -s "$d/langfuse.env" ] && echo empty-before-setup
        mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")"
        printf "%s\n" LANGFUSE_SALT=salt LANGFUSE_DB_PASSWORD=dbpw LANGFUSE_NEXTAUTH_SECRET=ns \
            LANGFUSE_ENCRYPTION_KEY=ek LANGFUSE_CLICKHOUSE_PASSWORD=chpw LANGFUSE_PUBLIC_KEY=pk-lf-x \
            LANGFUSE_SECRET_KEY=sk-lf-y LANGFUSE_ADMIN_PASSWORD=adm S3_ENDPOINT=http://s3:3900 \
            S3_ACCESS_KEY_ID=ak S3_SECRET_ACCESS_KEY=sk LANGFUSE_URL=http://lab:3001 > "$AI_ENGINEERING_LAB_ENV_FILE"
        write_langfuse_env "$d"
        stat -c %a "$d/langfuse.env"
        cat "$d/langfuse.env"'
    assert_success
    assert_output_contains "empty-before-setup"
    assert_output_contains "600"
    assert_output_contains "DATABASE_URL=postgresql://langfuse:dbpw@pg:5432/langfuse"
    assert_output_contains "NEXTAUTH_URL=http://lab:3001"
    assert_output_contains "LANGFUSE_S3_EVENT_UPLOAD_ENDPOINT=http://s3:3900"
    assert_output_contains "LANGFUSE_INIT_PROJECT_SECRET_KEY=sk-lf-y"
    assert_output_contains "TELEMETRY_ENABLED=false"
}

@test "LiteLLM gets the Langfuse callback only once Langfuse's keys are in .env, and only once" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'f=$(mktemp); printf "litellm_settings:\n  drop_params: true\n" > "$f"
        mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")"; : > "$AI_ENGINEERING_LAB_ENV_FILE"
        write_litellm_callbacks "$f"; grep -c success_callback "$f" || true
        printf "%s\n" LANGFUSE_PUBLIC_KEY=pk LANGFUSE_HOST=http://x:3000 > "$AI_ENGINEERING_LAB_ENV_FILE"
        write_litellm_callbacks "$f"; write_litellm_callbacks "$f"; grep -c success_callback "$f"'
    assert_success
    assert_output "0
1"
}

@test "only Langfuse's web container is published; its stores are on a private network" {
    local f
    for f in clickhouse valkey langfuse-worker; do
        if grep -q '^PublishPort=' "$REPO_ROOT/quadlets/langfuse/ailab-$f.container"; then _fail "$f is published"; fi
    done
    for f in clickhouse valkey; do
        if grep -q 'ailab-net' "$REPO_ROOT/quadlets/langfuse/ailab-$f.container"; then _fail "$f is on the shared network"; fi
    done
}
