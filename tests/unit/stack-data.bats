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
            STACK_CONFIG_FILES STACK_RUNTIMES SERVICE_INFO SERVICE_UFW_PORTS' "$1") || return 1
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
        mode=rw
        if [[ ",$opts," == *,ro,* ]]; then mode=ro; fi
        echo "$src $dst $mode"
    done
}

# ── Compose files ─────────────────────────────────────────────
# A small reader for the layout these files use (two-space indents, block
# style); the test image has no YAML parser.

compose_file() { echo "$REPO_ROOT/compose/$1/compose.yaml"; }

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
    assert_equal "$(names_in "$REPO_ROOT/quadlets/shared")" ai-engineering-lab.network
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
        assert_equal "podman $stack: $mounted" \
            "podman $stack: $(items "${STACK_CONFIG_FILES[$stack]:-}" | sorted)"

        mounted=$(for svc in $(compose_services "$stack"); do
            compose_mounts "$stack" "$svc"
        done | sed -n 's|^\./\([^ ]*\) .*|\1|p' | sorted)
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
            "$stack: $(service_stems "$stack")"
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

@test "monitoring runs podman-exporter under Podman and cAdvisor under Docker" {
    load_stacks podman
    [[ "${STACK_SERVICES[monitoring]}" == *podman-exporter.service* ]]
    [[ "${STACK_SERVICES[monitoring]}" != *cadvisor* ]]
    [[ "${STACK_IMAGES[monitoring]}" == *prometheus-podman-exporter* ]]
    load_stacks docker
    [[ "${STACK_SERVICES[monitoring]}" == *cadvisor.service* ]]
    [[ "${STACK_SERVICES[monitoring]}" != *podman-exporter* ]]
    [[ "${STACK_IMAGES[monitoring]}" == *cadvisor* ]]
}

@test "quadlet images are the Podman STACK_IMAGES" {
    local stack
    load_stacks podman
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(quadlet_values "$stack" container Image | sorted | uniq)" \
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
        assert_equal "$stack: $(quadlet_values "$stack" container Network | grep -vx ai-engineering-lab.network | sorted | uniq)" \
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
            "$stack: default $(quadlet_values "$stack" network NetworkName)"$'\n'"lab ai-engineering-lab"
    done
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
    [ -n "$cmd" ] || _fail "$2 has no health check"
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

# The runtime-specific exporters have no counterpart to compare with.
@test "runtime-specific containers have a health check and a memory limit" {
    local file
    file=$(quadlet monitoring podman-exporter.container)
    [ -n "$(qvals "$file" HealthCmd)" ]
    [[ "$(qvals "$file" PodmanArgs)" == *--memory=* ]]
    [ -n "$(compose_field monitoring cadvisor healthcheck)" ]
    [ -n "$(compose_field monitoring cadvisor mem_limit)" ]
}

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
    local svc port expected
    load_stacks podman
    for svc in "${!SERVICE_INFO[@]}"; do
        port=$(service_port_of "${svc%.service}")
        expected="${port:+$port/tcp}"
        assert_equal "$svc: ${SERVICE_UFW_PORTS[$svc]:-}" "$svc: $expected"
    done
    for svc in "${!SERVICE_UFW_PORTS[@]}"; do
        [ -n "${SERVICE_INFO[$svc]:-}" ] || _fail "UFW rule for unknown service $svc"
    done
}

# ── Config files that name services and ports ─────────────────

@test "Prometheus scrapes its own runtime's exporters" {
    local rt config targets target exporter
    for rt in podman docker; do
        load_stacks "$rt"
        config="$REPO_ROOT/configs/monitoring/prometheus.yml"
        if [ "$rt" = docker ]; then config="$REPO_ROOT/configs/monitoring/prometheus.docker.yml"; fi
        targets=$(sed -n 's/.*targets: \["\([^"]*\)"\].*/\1/p' "$config")
        for target in $targets; do
            [ "${target%:*}" = localhost ] \
                || [[ ",${STACK_SERVICES[monitoring]}," == *",${target%:*}.service,"* ]] \
                || _fail "$rt: Prometheus scrapes $target, which the stack doesn't run"
        done
        for exporter in $(service_stems monitoring | grep -vxE 'prometheus|grafana'); do
            grep -q "^$exporter:" <<< "$targets" || _fail "$rt: $exporter isn't scraped"
        done
    done
}

@test "Grafana's data source points at the Prometheus container" {
    load_stacks podman
    assert_equal "$(sed -n 's/^ *url: //p' "$REPO_ROOT/configs/monitoring/grafana-datasource.yml")" \
        "http://prometheus:$(service_port_of prometheus)"
}

@test "the Caddy installer reaches each service on the right ports" {
    local stack svc port published count=0
    # shellcheck disable=SC2016  # the script's own text, matched literally
    local calls='s/^[a-z]*_upstream=\$(lab_endpoint \(.*\))$/\1/p'
    load_stacks podman
    while read -r stack svc port published; do
        assert_equal "$svc: $published" "$svc: $(service_port_of "$svc")"
        assert_equal "$svc: $(compose_list "$stack" "$svc" ports | grep -c "^$published:$port\$")" "$svc: 1"
        assert_file_contains "$REPO_ROOT/configs/caddy-proxy/Caddyfile" "reverse_proxy __${svc^^}_UPSTREAM__"
        count=$((count + 1))
    done < <(sed -n "$calls" "$REPO_ROOT/scripts/install-caddy-proxy.sh")
    assert_equal "$count" "$(grep -c reverse_proxy "$REPO_ROOT/configs/caddy-proxy/Caddyfile")"
}
