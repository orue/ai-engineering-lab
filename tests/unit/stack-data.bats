#!/usr/bin/env bats
# Stack data consistency: the arrays in lib-ai-engineering-lab.sh, compose/ and
# configs/ describe the same stacks. Nothing is faked: these tests read the
# repo's own files.

load ../helpers

setup() { sandbox_setup; use_runtime docker; }

# ── The library's arrays ──────────────────────────────────────

# Load the stack arrays into this shell.
load_stacks() {
    local dump
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    dump=$(lib 'declare -p STACK_ORDER STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES \
            STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS STACK_CONFIG_FILES \
            SERVICE_INFO SERVICE_UFW_PORTS SERVICE_UFW_EXEMPT') || return 1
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

# "<stack> <override file>" for every compose file of every stack.
compose_files_of() { names_in "$REPO_ROOT/compose/$1" | grep -E '^compose.*\.yaml$'; }

# ── The arrays themselves ─────────────────────────────────────

@test "every stack has an entry in every required array" {
    local stack array
    load_stacks
    [ "${#STACK_ORDER[@]}" -gt 0 ]
    for stack in "${STACK_ORDER[@]}"; do
        for array in STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES \
            STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS; do
            local -n ref="$array"
            [ -n "${ref[$stack]:-}" ] || _fail "${array}[$stack] is missing"
            unset -n ref
        done
    done
}

@test "no array has an entry for a stack outside STACK_ORDER" {
    local array key
    load_stacks
    assert_equal "$(printf '%s\n' "${STACK_ORDER[@]}" | sort | uniq -d)" ""
    for array in STACK_NAMES STACK_DESCRIPTIONS STACK_SERVICES \
        STACK_VOLUMES STACK_IMAGES STACK_SCRIPTS STACK_CONFIG_FILES; do
        local -n ref="$array"
        for key in "${!ref[@]}"; do
            [[ " ${STACK_ORDER[*]} " == *" $key "* ]] || _fail "$array has unknown stack $key"
        done
        unset -n ref
    done
}

@test "every service has well-formed SERVICE_INFO and belongs to one stack" {
    local stack svc
    load_stacks
    local services=""
    for stack in "${STACK_ORDER[@]}"; do
        services+="$(items "${STACK_SERVICES[$stack]}")"$'\n'
    done
    assert_equal "$(sorted <<< "$services" | uniq -d)" ""
    for svc in $services; do
        # A port goes with tcp or http; internal services have neither.
        [[ "${SERVICE_INFO[$svc]:-}" =~ ^[^:]+:([0-9]+:(tcp|http)|:none)$ ]] \
            || _fail "bad SERVICE_INFO for $svc: '${SERVICE_INFO[$svc]:-}'"
    done
    assert_equal "$(sorted <<< "$services" | uniq)" "$(printf '%s\n' "${!SERVICE_INFO[@]}" | sort)"
}

# ── Files on disk ─────────────────────────────────────────────

@test "listed compose files, config files and install scripts exist" {
    local stack f
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for f in $(items "${STACK_CONFIG_FILES[$stack]:-}"); do
            [ -f "$REPO_ROOT/configs/$stack/$f" ] || _fail "missing configs/$stack/$f"
        done
        [ -f "$(compose_file "$stack")" ] || _fail "missing compose/$stack/compose.yaml"
        [ -x "$REPO_ROOT/scripts/${STACK_SCRIPTS[$stack]}" ] \
            || _fail "scripts/${STACK_SCRIPTS[$stack]} is missing or not executable"
    done
}

@test "compose/ has one directory per stack, and each project is named after it" {
    local stack
    load_stacks
    assert_equal "$(names_in "$REPO_ROOT/compose")" "$(printf '%s\n' "${STACK_ORDER[@]}" | sort)"
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$(sed -n 's/^name: //p' "$(compose_file "$stack")")" "$stack"
    done
}

@test "a stack's compose folder holds only compose files" {
    local stack f
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for f in $(names_in "$REPO_ROOT/compose/$stack"); do
            [[ "$f" =~ ^compose(\.[a-z0-9-]+)?\.yaml$ ]] || _fail "compose/$stack/$f isn't a compose file"
        done
    done
}

@test "a stack with config files has no unlisted ones" {
    local stack f base
    load_stacks
    for stack in "${!STACK_CONFIG_FILES[@]}"; do
        for f in $(names_in "$REPO_ROOT/configs/$stack"); do
            # A <name>.docker.<ext> file replaces <name>.<ext>.
            base="${f/.docker./.}"
            [[ ",${STACK_CONFIG_FILES[$stack]}," == *",$base,"* ]] \
                || _fail "configs/$stack/$f isn't in STACK_CONFIG_FILES"
        done
    done
}

@test "the config files a stack mounts are its STACK_CONFIG_FILES" {
    local stack f svc mounted
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        # Override files count too: the Forgejo runner is only in
        # compose.runner.yaml (the compose.gpu.yaml files mount no config).
        mounted=$(for f in $(compose_files_of "$stack"); do
            for svc in $(COMPOSE_NAME="$f" compose_services "$stack"); do
                COMPOSE_NAME="$f" compose_mounts "$stack" "$svc"
            done
        done | sed -n 's|^\./\([^ ]*\) .*|\1|p' | sort -u | sorted)
        # An environment file other than .env is a config file too.
        mounted=$({ echo "$mounted"; for f in $(compose_files_of "$stack"); do
            for svc in $(COMPOSE_NAME="$f" compose_services "$stack"); do
                COMPOSE_NAME="$f" compose_field "$stack" "$svc" env_file | sed -n 's/^- path: //p'
            done
        done | grep -vx '\.env' | sort -u; } | sed '/^$/d' | sorted)
        assert_equal "$stack: $mounted" \
            "$stack: $(items "${STACK_CONFIG_FILES[$stack]:-}" | sorted)"
    done
}

# ── Containers, images, volumes and networks ──────────────────

@test "each service is a compose service with the same container name" {
    local stack svc
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(compose_services "$stack" | sorted)" "$stack: $(service_stems "$stack")"
        for svc in $(compose_services "$stack"); do
            assert_equal "$(compose_field "$stack" "$svc" container_name)" "$svc"
        done
    done
}

@test "compose images are the STACK_IMAGES" {
    local stack svc
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        assert_equal "$stack: $(for svc in $(compose_services "$stack"); do
            compose_field "$stack" "$svc" image
        done | sorted | uniq)" "$stack: $(items "${STACK_IMAGES[$stack]}" | sorted)"
    done
}

@test "stack images name their registry and a fixed tag" {
    local stack image
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for image in $(items "${STACK_IMAGES[$stack]}"); do
            [[ "$image" == localhost/ailab-* ]] && continue
            [[ "$image" =~ ^[a-z0-9.-]+\.[a-z]+/[a-z0-9./_-]+:[A-Za-z0-9._-]+$ ]] \
                || _fail "$image isn't <registry>/<name>:<tag>"
            [[ "$image" != *:latest ]] || _fail "$image isn't pinned"
        done
    done
}

@test "compose files declare exactly STACK_VOLUMES, each under its own name" {
    local stack
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        # compose_mounts compares mounts by key, so key and name must agree.
        assert_equal "$stack: $(compose_declared "$stack" volumes | sorted)" \
            "$stack: $(items "${STACK_VOLUMES[$stack]}" | sed 's/.*/& &/' | sorted)"
    done
}

# A mount source that isn't a path or a ${...} setting is a named volume.
@test "containers mount every declared volume, and only declared ones" {
    local stack svc f src
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        local mounted=""
        for f in $(compose_files_of "$stack"); do
            for svc in $(COMPOSE_NAME="$f" compose_services "$stack"); do
                mounted+="$(COMPOSE_NAME="$f" compose_mounts "$stack" "$svc" \
                    | cut -d' ' -f1 | grep -vE '^(\.|/|\$|$)' || true)"$'\n'
            done
        done
        assert_equal "$stack: $(sorted <<< "$mounted" | uniq)" \
            "$stack: $(items "${STACK_VOLUMES[$stack]}" | sorted)"
    done
}

@test "every compose service has a memory limit" {
    local stack svc
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(compose_services "$stack"); do
            [ -n "$(compose_field "$stack" "$svc" mem_limit)" ] || _fail "$stack: $svc has no memory limit"
        done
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

@test "compose declares the shared network as external, under its own name" {
    local stack
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        compose_declared "$stack" networks | grep -qx 'lab ailab-net' || continue
        grep -qE '^    external: true' "$(compose_file "$stack")" || _fail "$stack: ailab-net isn't external"
    done
}

# ── Ports ─────────────────────────────────────────────────────

@test "each service is published on its SERVICE_INFO port" {
    local stack svc
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(service_stems "$stack"); do
            assert_equal "$svc: $(compose_list "$stack" "$svc" ports | head -n1 | cut -d: -f1)" \
                "$svc: $(service_port_of "$svc")"
        done
    done
}

@test "UFW rules cover exactly the services with a port" {
    local svc port expected rule
    load_stacks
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
    load_stacks
    for stack in "${STACK_ORDER[@]}"; do
        for svc in $(service_stems "$stack"); do
            rule="${SERVICE_UFW_PORTS[$svc.service]:-}"
            [ -n "$rule" ] || continue
            published=$(compose_list "$stack" "$svc" ports | cut -d: -f1)
            IFS=',' read -ra ports <<< "${rule%/tcp}"
            for p in "${ports[@]}"; do
                grep -qx "$p" <<< "$published" || _fail "$svc: UFW opens $p, which it doesn't publish"
            done
        done
    done
}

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
SOCKET_PATTERN='docker\.sock|/var/run/docker'

@test "no container mounts the Docker socket" {
    local f
    for f in "$REPO_ROOT"/compose/*/*.yaml; do
        # Checked by name below; the file holds nothing else.
        case "${f##*/}" in compose.runner.yaml) continue ;; esac
        if grep -E "$SOCKET_PATTERN" "$f" | grep -vq '^ *#'; then
            _fail "$f mounts the Docker socket"
        fi
    done
}

@test "the Forgejo runner gets only the user's own socket, and is the only container there" {
    local c="$REPO_ROOT/compose/forgejo/compose.runner.yaml" src
    assert_equal "$(COMPOSE_NAME=compose.runner.yaml compose_field forgejo "$SOCKET_EXEMPT" container_name)" "$SOCKET_EXEMPT"
    assert_equal "$(COMPOSE_NAME=compose.runner.yaml compose_services forgejo)" "$SOCKET_EXEMPT"
    # The host side of every socket mount is the user's runtime directory:
    # never root's daemon (/var/run/docker.sock, /run/docker.sock).
    while IFS=: read -r src _; do
        [[ "$src" =~ $SOCKET_PATTERN ]] || continue
        # shellcheck disable=SC2016  # a literal ${...}, as compose spells it
        [[ "$src" == '${XDG_RUNTIME_DIR'* ]] || _fail "runner socket from $src"
    done < <(COMPOSE_NAME=compose.runner.yaml compose_list forgejo "$SOCKET_EXEMPT" volumes)
    for src in /var/run/docker.sock /run/docker.sock; do
        ! grep -v '^ *#' "$c" | grep -E "(=|- )$src:" || _fail "the runner mounts $src"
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
    local svc
    for svc in ailab-clickhouse ailab-valkey ailab-langfuse-worker; do
        [ -z "$(compose_field langfuse "$svc" ports)" ] || _fail "$svc is published"
    done
    for svc in ailab-clickhouse ailab-valkey; do
        if compose_list langfuse "$svc" networks | grep -qx lab; then _fail "$svc is on the shared network"; fi
    done
}
