#!/usr/bin/env bats
# destroy.sh and reset.sh, run whole against fake runtimes: what they remove,
# what they keep, and what it takes to make them remove anything.
#
# How they handle a stack that can't be fully removed is in destroy-stack.bats.
#
# Single-quoted code runs later, in a stub or in lib's shell. $args is split
# into options on purpose.
# shellcheck disable=SC2016,SC2086

load ../helpers

setup() { sandbox_setup; }

# ── Fixtures ──────────────────────────────────────────────────

STACKS=(postgres object-storage llm jupyter dashboard)

# script <input> <name> [args...] — run scripts/<name> with that on stdin.
script() { bash "$REPO_ROOT/scripts/$2" "${@:3}" <<< "$1"; }
destroy() { script "$1" destroy.sh; }
reset() { run_script reset.sh "$@"; }

# populate podman|docker — every stack's containers, networks, volumes and
# images exist, beside some the project didn't create.
populate() {
    local kind name
    fake_world "$1"
    while read -r kind name; do
        if [ "$kind" = image ]; then
            # Docker lists Docker Hub images by their short names.
            if [ "$1" = docker ]; then name="${name#docker.io/}" name="${name#library/}"; fi
            has_image "$name"
        else
            exists "$kind" "$name"
        fi
    done < <(lib 'act_as_runtime "$1"
        for s in "${STACK_ORDER[@]}"; do
            for x in ${STACK_SERVICES[$s]//,/ }; do echo "container ${x%.service}"; done
            for x in ${STACK_VOLUMES[$s]//,/ }; do echo "volume $x"; done
            for x in ${STACK_QUADLETS[$s]//,/ }; do
                case "$x" in *.network) echo "network ${x%.network}" ;; esac
            done
            for x in ${STACK_IMAGES[$s]//,/ }; do echo "image $x"; done
        done | sort -u' "$1")
    exists container my-container
    exists volume my-volume
    exists network my-network
    has_image example.org/mine:1
}

# A server with every stack installed. Docker is rootless here, with a socket,
# so the scripts find its daemon up.
server() {
    # Only this runtime is installed.
    unstub podman
    unstub docker
    if [ "$1" = podman ]; then
        podman_host
    else
        rootless_docker_host
    fi
    populate "$1"
}

# One removed stack's definition and what it created.
old_stack() {
    if [ "${1:-podman}" = podman ]; then
        mkdir -p "$QUADLET_DIR"
        printf '[Volume]\nVolumeName=mongodb-data\n' > "$QUADLET_DIR/mongodb.volume"
        printf '[Unit]\nDescription=MongoDB 8.0 Document Database\n[Container]\nContainerName=mongodb\n' \
            > "$QUADLET_DIR/mongodb.container"
    else
        mkdir -p "$(compose_dir)/mongodb"
        touch "$(compose_dir)/mongodb/compose.yaml"
        in_project mongodb containers mongodb
        in_project mongodb volumes mongodb-data
    fi
    exists container mongodb
    exists volume mongodb-data
}

# podman-style: systemd knows a service when its quadlet is deployed.
installed_by_quadlet() {
    stub systemctl 'case "${2:-}" in
        is-active|is-enabled) [ -f "$QUADLET_DIR/${3%.service}.container" ] ;;
    esac'
}

# fake_gum <yes/no answers...> — gum's menus: confirmations get the answers in
# order (then "no"), the list gets $GUM_CHOICE and the text field $GUM_TYPED.
fake_gum() {
    printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/answers"
    stub gum "answers='$BATS_TEST_TMPDIR/answers'"'
case "$1" in
    style) printf "%s\n" "${@: -1}" ;;
    filter|choose) cat > /dev/null; [ -n "${GUM_CHOICE:-}" ] && echo "$GUM_CHOICE" ;;
    confirm) a=$(head -n 1 "$answers"); sed -i 1d "$answers"; [ "$a" = y ] ;;
    input) echo "${GUM_TYPED:-}" ;;
esac'
    unset AI_ENGINEERING_LAB_NO_GUM
}

LAB_ONLY="Lab only"
FULL="Full Podman reset — the lab + ALL other Podman containers, images and volumes"

# sudo that runs the command, and ufw with two of the lab's rules among others.
firewall() {
    stub sudo 'if [ "$1" = -n ]; then shift; fi; "$@"'
    stub ufw 'if [ "$1" = status ]; then cat <<EOF
Status: active

     To                         Action      From
     --                         ------      ----
[ 1] 22/tcp                     ALLOW IN    Anywhere                   # SSH
[ 2] 3000/tcp                   ALLOW IN    Anywhere                   # ai-engineering-lab: Grafana
[ 3] 8000/tcp                   ALLOW IN    Anywhere
[ 4] 5432/tcp                   ALLOW IN    Anywhere                   # ai-engineering-lab: PostgreSQL
EOF
fi'
}

# Stub calls that change something (gum only shows prompts).
changes() {
    grep -v '^gum ' "$STUB_LOG" \
        | grep -E '(^| )(rm|rmi|stop|start|enable|disable|down|prune|delete|--force|daemon-reload|reset)( |$)' \
        || true
}
removed() { sed -n "s/^$1 $2 rm //p" "$STUB_LOG" | sort; }

# ── destroy.sh ────────────────────────────────────────────────

# Podman with only the named stacks deployed.
only_installed() {
    local stack
    use_runtime podman
    populate podman
    installed_by_quadlet
    mkdir -p "$QUADLET_DIR"
    for stack in "$@"; do cp "$REPO_ROOT/quadlets/$stack"/* "$QUADLET_DIR/"; done
}

@test "destroy: with nothing installed it says so and changes nothing" {
    only_installed
    run destroy ""
    assert_success
    assert_output_contains "No stacks installed on this server."
    assert_equal "$(changes)" ""
}

@test "destroy: the menu offers only installed stacks" {
    only_installed postgres llm
    run destroy q
    assert_success
    assert_output_contains "1) PostgreSQL + CloudBeaver"
    assert_output_contains "2) LLM gateway"
    assert_output_contains "3) Destroy ALL installed stacks"
    refute_output_contains "Caddy Proxy"
}

@test "destroy: quitting or an invalid choice changes nothing" {
    local choice before
    only_installed postgres
    before=$(snapshot)
    for choice in q Q; do
        run destroy "$choice"
        assert_success
    done
    for choice in "" 0 3 postgres; do
        run destroy "$choice"
        assert_failure 1
    done
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "destroy: one stack is destroyed after a yes, and only that one" {
    only_installed postgres llm
    run destroy $'2\ny'
    assert_success
    assert_output_contains "Destroy complete"
    assert_equal "$(removed podman volume)" "ailab-ollama-data"
    [ -e "$QUADLET_DIR/ailab-postgres.container" ]
    [ ! -e "$QUADLET_DIR/ailab-litellm.container" ]
}

@test "destroy: declining one stack changes nothing and claims nothing" {
    local before
    only_installed postgres
    before=$(snapshot)
    run destroy $'1\nn'
    assert_success
    assert_output_contains "Aborted."
    refute_output_contains "Destroy complete"
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "destroy: all stacks need a yes and then YES" {
    only_installed "${STACKS[@]}"
    run destroy $'6\ny\nYES'
    assert_success
    assert_output_contains "Destroy complete"
    assert_equal "$(removed podman volume | wc -l)" 7
    assert_equal "$(find "$QUADLET_DIR" -name '*.container' -o -name '*.volume' -o -name '*.network')" ""
}

@test "destroy: anything short of yes and YES keeps every stack" {
    local input before
    only_installed "${STACKS[@]}"
    before=$(snapshot)
    for input in $'6\nn' $'6' $'6\ny\nyes' $'6\ny\nY' $'6\ny\n' $'6\ny'; do
        run destroy "$input"
        assert_success
        assert_output_contains "Aborted."
        refute_output_contains "Destroy complete"
    done
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "destroy: 'all installed stacks' spares stacks that aren't installed" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        if [ "$rt" = podman ]; then
            only_installed postgres llm
        else
            rootless_docker_host
            # Removed with their data kept: no containers or compose folders.
            rm -rf "$(compose_dir)"/{dashboard,object-storage,jupyter,langfuse,pipelines,monitoring,monitoring-agent}
            fake_runtime docker "" 'case "$*" in
    "container inspect "*" ailab-dashboard"|"container inspect "*" ailab-garage"|"container inspect "*" ailab-jupyter"|"container inspect "*" ailab-prometheus"|"container inspect "*" ailab-loki"|"container inspect "*" ailab-grafana"|"container inspect "*" ailab-node-exporter"|"container inspect "*" ailab-cadvisor"|"container inspect "*" ailab-alloy"|"container inspect "*" ailab-gpu-exporter"|"container inspect "*" ailab-clickhouse"|"container inspect "*" ailab-valkey"|"container inspect "*" ailab-langfuse-worker"|"container inspect "*" ailab-langfuse-web"|"container inspect "*" ailab-airflow-api"|"container inspect "*" ailab-airflow-scheduler"|"container inspect "*" ailab-airflow-dag-processor"|"container inspect "*" ailab-airflow-triggerer") exit 1 ;;
esac'
        fi
        : > "$STUB_LOG"
        run destroy $'3\ny\nYES'
        assert_success
        assert_output_contains "Destroy complete"
        refute_output_contains "Caddy Proxy"
        assert_equal "$rt: $(removed "$rt" volume | sort)" "$rt: ailab-cloudbeaver-data
ailab-ollama-data
ailab-postgres-data"
        assert_equal "$(removed "$rt" network | sort)" "ailab-llm
ailab-postgres"
        refute_called "rm -f ailab-garage"
        refute_called "rm -f ailab-dashboard"
        refute_called "rmi docker.io/library/caddy"
    done
}

@test "destroy: 'all' with only another server's stacks installed destroys nothing" {
    only_installed llm
    write_conf DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=2 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgres \
        SERVER_2_NAME=beta SERVER_2_IP=10.0.0.2 SERVER_2_STACKS=llm
    run destroy 2
    assert_success
    assert_output_contains "No stacks to destroy on this server."
    refute_output_contains "Destroy complete"
    assert_equal "$(changes)" ""
}

@test "destroy: declining 'all' doesn't report it as complete" {
    only_installed postgres
    run destroy $'2\nn'
    assert_success
    assert_output_contains "Aborted."
    refute_output_contains "Destroy complete"
    assert_equal "$(changes)" ""
}

@test "destroy: on one of several servers, all means this server's stacks" {
    only_installed "${STACKS[@]}"
    write_conf DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=2 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgres \
        SERVER_2_NAME=beta SERVER_2_IP=10.0.0.2 SERVER_2_STACKS=dashboard,object-storage,llm,jupyter
    run destroy $'6\ny\nYES'
    assert_success
    assert_equal "$(removed podman volume | sort)" "ailab-cloudbeaver-data
ailab-postgres-data"
    [ -e "$QUADLET_DIR/ailab-litellm.container" ]
}

@test "destroy: cancelling the gum menu changes nothing" {
    only_installed postgres
    fake_gum
    run destroy ""
    assert_success
    assert_output_contains "Cancelled."
    assert_equal "$(changes)" ""
}

@test "destroy: cancelling the gum text field isn't reported as complete" {
    only_installed postgres
    fake_gum y
    stub gum 'case "$1" in
    style) printf "%s\n" "${@: -1}" ;;
    filter|choose) cat > /dev/null; echo "Destroy ALL installed stacks" ;;
    input) exit 130 ;;
esac'
    run destroy ""
    assert_success
    assert_output_contains "Aborted."
    refute_output_contains "Destroy complete"
    assert_equal "$(changes)" ""
}

@test "destroy: a recorded runtime that isn't installed is an error" {
    only_installed postgres
    unstub podman
    run destroy ""
    assert_failure 1
    assert_output_contains "Podman is the active runtime (RUNTIME=podman), but it isn't installed."
    refute_output_contains "No stacks installed"
}

@test "destroy: before setup with no runtime installed there's nothing to destroy" {
    run destroy ""
    assert_success
    assert_output_contains "No container runtime is set up, so no stacks are installed — nothing to destroy."
}

@test "destroy: before setup the error says what to do" {
    fake_runtime podman
    run destroy ""
    assert_failure 1
    assert_output_contains "No container runtime is set up"
    assert_output_contains "Set one up:"
}

# ── An active runtime that can't be queried ───────────────────

UNREACHABLE=(daemon-down not-answering podman-not-answering no-user-systemd)

# unreachable <case> — a server with every stack and an old one, whose active
# runtime is installed but can't be queried. Sets $reason, the message's start.
unreachable() {
    rm -rf "$HOME/.config" "$(world)" "$BATS_TEST_TMPDIR/xdg"
    case "$1" in
        daemon-down)
            server docker; old_stack docker
            rm "$XDG_RUNTIME_DIR/docker.sock"
            fake_runtime docker "" 'exit 1'
            reason="The Docker daemon isn't running" ;;
        not-answering)
            # The socket is there, but nothing answers on it.
            server docker; old_stack docker
            fake_runtime docker "" 'exit 1'
            reason="Docker isn't answering" ;;
        podman-not-answering)
            server podman; old_stack
            fake_runtime podman "" 'exit 125'
            reason="Podman isn't answering" ;;
        no-user-systemd)
            server podman; old_stack
            stub systemctl 'exit 1'
            reason="There's no systemd user session for Podman" ;;
    esac
    : > "$STUB_LOG"
}

@test "destroy: an unreachable runtime isn't reported as nothing installed" {
    local c before
    for c in "${UNREACHABLE[@]}"; do
        unreachable "$c"
        before=$(snapshot)
        run destroy $'1\ny'
        assert_failure 1
        assert_output_contains "$reason"
        refute_output_contains "No stacks installed"
        assert_equal "$c: $(changes)" "$c: "
        assert_equal "$(snapshot)" "$before"
    done
}

@test "rootful Docker without the docker group is queried through sudo" {
    use_runtime docker
    stub sudo '"$@"'
    # The real socket's path can't be faked, so say what the checks would.
    local snippet='runtime_status() { echo needs-sudo; }; _ENGINE_SUDO=true; runtime_query_problem'
    run lib "$snippet"
    assert_success
    assert_output "  Checking Docker (needs sudo)..."
    assert_called "sudo docker ps -q"

    stub sudo 'exit 1'
    run lib "$snippet"
    assert_output_contains "Docker didn't answer through sudo"
}

# ── reset.sh: arguments and safety ────────────────────────────

@test "reset: --help shows the usage and changes nothing" {
    server podman
    run reset --help
    assert_success
    assert_output_contains "--dry-run"
    assert_output_contains "--keep-firewall"
    assert_equal "$(changes)" ""
}

@test "reset: --help prints only the usage" {
    run reset --help
    assert_success
    assert_equal "$(head -n 1 <<< "$output" | cut -c 1-8)" "reset.sh"
    assert_equal "$(tail -n 1 <<< "$output")" "  --keep-firewall    Keep those UFW rules (don't ask)"
    refute_output_contains "set -euo pipefail"
}

@test "reset: an unknown option fails before anything happens" {
    server podman
    run reset --yes --wipe-everything
    assert_failure 1
    assert_output_contains "Unknown option: --wipe-everything"
    assert_equal "$(changes)" ""
}

@test "reset: an unfinished runtime switch blocks every real run" {
    local args before
    server podman
    old_stack
    write_state 'RUNTIME_SWITCH_IN_PROGRESS=podman docker postgres'
    before=$(snapshot)
    for args in "--yes" "--yes --full" "--yes --leftovers" ""; do
        run reset $args
        assert_failure 1
        assert_output_contains "A runtime switch didn't finish."
    done
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
    run reset --dry-run
    assert_success
}

@test "reset: --dry-run changes nothing, whatever else is asked for" {
    local rt args before
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        old_stack "$rt"
        firewall
        before=$(snapshot)
        : > "$STUB_LOG"
        for args in "" "--full" "--yes --full --wipe-settings --remove-firewall" "--leftovers"; do
            run reset --dry-run $args
            assert_success
            assert_output_contains "Dry run — nothing was changed."
        done
        assert_equal "$rt: $(changes)" "$rt: "
        assert_equal "$(snapshot)" "$before"
    done
}

@test "reset: the dry run lists the lab's things and no others" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        old_stack "$rt"
        firewall
        run reset --dry-run
        assert_success
        assert_output_contains "ailab-postgres-data"
        assert_output_contains "docker.io/pgvector/pgvector:0.8.7-pg17-trixie"
        assert_output_contains "ai-engineering-lab: Grafana"
        assert_output_contains "$(env_file)"
        assert_output_contains "mongodb-data"
        refute_output_contains "my-"
        refute_output_contains "example.org/mine"
        refute_output_contains "8000/tcp"
        refute_output_contains "# SSH"
    done
}

# ── reset.sh: confirmation ────────────────────────────────────

@test "reset: cancelling, declining or mistyping RESET changes nothing" {
    local before typed
    server podman
    old_stack
    firewall
    before=$(snapshot)

    fake_gum y
    GUM_CHOICE="" run reset
    assert_success
    assert_output_contains "Cancelled."

    fake_gum n
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset
    assert_success
    assert_output_contains "Aborted."

    for typed in "" reset YES "RESET "; do
        fake_gum y
        GUM_CHOICE="$LAB_ONLY" GUM_TYPED="$typed" run reset
        assert_success
        assert_output_contains "Aborted."
    done
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "reset: without gum or a terminal it cancels and changes nothing" {
    # The plain menu reads /dev/tty, which --local may have.
    if { : < /dev/tty; } 2> /dev/null; then skip "there is a terminal"; fi
    local before
    server podman
    before=$(snapshot)
    run reset
    assert_success
    assert_output_contains "Cancelled."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "reset: a yes and RESET remove the lab, keeping settings and rules by default" {
    server podman
    firewall
    fake_gum y n n
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset
    assert_success
    assert_called "gum confirm Permanently delete the items above?"
    assert_called "gum confirm Also delete the 2 firewall rule(s)"
    assert_called "gum confirm Also delete .env and .ai-engineering-lab.conf?"
    assert_called "podman volume rm ailab-postgres-data"
    refute_called "ufw --force delete"
    [ -f "$(env_file)" ]
    [ -f "$(conf_file)" ]
}

# ── reset.sh: what a lab-only reset removes ───────────────────

@test "reset: --yes removes every stack's resources and definitions" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        : > "$STUB_LOG"
        run reset --yes
        assert_success
        assert_output_contains "Uninstall / reset complete"
        assert_equal "$rt: $(removed "$rt" volume | sort)" "$rt: $(printf '%s\n' ailab-airflow-dags ailab-airflow-logs ailab-alloy-data ailab-clickhouse-data ailab-cloudbeaver-data \
            ailab-dashboard-app ailab-garage-data ailab-garage-meta ailab-grafana-data \
            ailab-jupyter-work ailab-loki-data ailab-ollama-data ailab-postgres-data \
            ailab-prometheus-data ailab-valkey-data)"
        assert_equal "$(removed "$rt" network | sort)" "$(printf 'ailab-%s\n' agent dashboard jupyter langfuse llm monitoring object-storage pipelines postgres)"
        assert_called "$rt rmi docker.io/library/alpine:latest"
        if [ "$rt" = podman ]; then
            assert_equal "$(tree "$QUADLET_DIR")" ".ai-engineering-lab.conf
.env"
        else
            assert_equal "$(tree "$(compose_dir)")" ""
        fi
    done
}

@test "reset: a lab-only reset prunes nothing" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        : > "$STUB_LOG"
        run reset --yes
        assert_success
        refute_called "prune"
    done
}

@test "reset: what the project didn't create is never named for removal" {
    local rt
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        mkdir -p "$QUADLET_DIR" "$HOME/.config/other"
        touch "$QUADLET_DIR/notes.txt" "$HOME/.config/other/keep"
        : > "$STUB_LOG"
        run reset --yes
        assert_success
        refute_called "my-"
        refute_called "example.org/mine"
        refute_called "rmi -f"
        refute_called "system reset"
        refute_called "system prune"
        [ -f "$QUADLET_DIR/notes.txt" ]
        [ -f "$HOME/.config/other/keep" ]
    done
}

@test "reset: --yes asks nothing and keeps settings, rules and leftover volumes" {
    local before
    server podman
    old_stack
    firewall
    fake_gum
    before=$(md5sum "$(env_file)" "$(conf_file)")
    run reset --yes
    assert_success
    refute_called "gum confirm"
    refute_called "gum input"
    assert_equal "$(md5sum "$(env_file)" "$(conf_file)")" "$before"
    refute_called "ufw --force delete"
    refute_called "volume rm mongodb-data"
    assert_output_contains "To remove it later: podman volume rm mongodb-data"
    [ ! -e "$QUADLET_DIR/mongodb.volume" ]
}

@test "reset: leftovers go before the stacks, and their volume is asked about" {
    server podman
    old_stack
    fake_gum y n n
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset
    assert_success
    assert_called "gum confirm Delete volume mongodb-data"
    refute_called "volume rm mongodb-data"
    assert_equal "$(grep -E '^podman rm -f' "$STUB_LOG" | head -n 1)" "podman rm -f mongodb"
}

@test "reset: on one of several servers, only this server's stacks go" {
    server podman
    write_conf DEPLOYMENT_MODE=multi THIS_SERVER=alpha SERVER_COUNT=2 \
        SERVER_1_NAME=alpha SERVER_1_IP=10.0.0.1 SERVER_1_STACKS=postgres \
        SERVER_2_NAME=beta SERVER_2_IP=10.0.0.2 SERVER_2_STACKS=dashboard,object-storage,llm,jupyter
    run reset --yes
    assert_success
    assert_equal "$(removed podman volume | sort)" "ailab-alloy-data
ailab-cloudbeaver-data
ailab-postgres-data"
    [ -e "$QUADLET_DIR/ailab-litellm.container" ]
}

@test "reset: a clean server has nothing to remove" {
    run reset --yes
    assert_success
    assert_output_contains "Nothing to remove — this server is already clean."
}

# ── reset.sh: settings and firewall ───────────────────────────

@test "reset: --wipe-settings backs both files up, then keeps only the runtime record" {
    server podman
    write_conf DEPLOYMENT_MODE=single
    local env conf
    env=$(cat "$(env_file)")
    conf=$(cat "$(conf_file)")
    run reset --yes --wipe-settings
    assert_success
    local backup
    backup=$(echo "$HOME"/ai-engineering-lab-reset-backup-*)
    assert_equal "$(cat "$backup/.env")" "$env"
    assert_equal "$(cat "$backup/.ai-engineering-lab.conf")" "$conf"
    assert_equal "$(stat -c %a "$backup")" 700
    [ ! -e "$(env_file)" ]
    assert_equal "$(cat "$(conf_file)")" 'RUNTIME="podman"'
}

@test "reset: answering yes to the settings question wipes them" {
    server podman
    fake_gum y y
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset
    assert_success
    [ ! -e "$(env_file)" ]
    local backup
    backup=$(echo "$HOME"/ai-engineering-lab-reset-backup-*)
    [ -f "$backup/.env" ]
}

@test "reset: --keep-settings keeps them without asking" {
    server podman
    fake_gum y y y
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset --keep-settings
    assert_success
    refute_called "gum confirm Also delete .env"
    [ -f "$(env_file)" ]
}

@test "reset: removing rules deletes only the lab's, highest number first" {
    server podman
    firewall
    run reset --yes --remove-firewall
    assert_success
    assert_equal "$(grep '^ufw --force' "$STUB_LOG")" "ufw --force delete 4
ufw --force delete 2"
}

@test "reset: --keep-firewall keeps the rules without asking" {
    server podman
    firewall
    fake_gum y y y
    GUM_CHOICE="$LAB_ONLY" GUM_TYPED=RESET run reset --keep-firewall --keep-settings
    assert_success
    refute_called "firewall rule(s)"
    refute_called "ufw --force delete"
}

@test "reset: --yes never prompts for a sudo password to read the rules" {
    server podman
    firewall
    stub sudo '[ "$1" = -n ] && exit 1; "$@"'
    run reset --yes
    assert_success
    assert_equal "$(grep '^sudo' "$STUB_LOG")" "sudo -n ufw status numbered"
    assert_output_contains "Firewall rules: not checked"
}

# ── reset.sh: full reset ──────────────────────────────────────

@test "reset: --full also resets Podman, after the stacks" {
    server podman
    run reset --yes --full
    assert_success
    assert_called "podman system reset --force"
    local stacks_at reset_at
    stacks_at=$(grep -n 'volume rm ailab-ollama-data' "$STUB_LOG" | cut -d: -f1)
    reset_at=$(grep -n 'system reset' "$STUB_LOG" | cut -d: -f1)
    [ "$stacks_at" -lt "$reset_at" ]
}

@test "reset: --full prunes everything under Docker" {
    server docker
    run reset --yes --full
    assert_success
    assert_called "docker system prune -a -f --volumes"
    refute_called "system reset"
}

@test "reset: choosing the full reset in the menu runs it" {
    server podman
    fake_gum y n
    GUM_CHOICE="$FULL" GUM_TYPED=RESET run reset
    assert_success
    assert_called "podman system reset --force"
}

@test "reset: --full still needs the confirmation" {
    local before
    server podman
    before=$(snapshot)
    fake_gum y
    GUM_TYPED=reset run reset --full
    assert_output_contains "Aborted."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "reset: a full reset takes leftover volumes without asking about each" {
    server podman
    old_stack
    fake_gum y n
    GUM_CHOICE="$FULL" GUM_TYPED=RESET run reset
    assert_success
    refute_called "gum confirm Delete volume"
    assert_output_contains "These go with the full Podman reset"
}

# ── reset.sh: --leftovers ─────────────────────────────────────

@test "reset: --leftovers touches only the leftovers" {
    local rt before
    for rt in podman docker; do
        rm -rf "$HOME/.config" "$(world)"
        server "$rt"
        before=$(snapshot)
        old_stack "$rt"
        firewall
        : > "$STUB_LOG"
        run reset --yes --leftovers --wipe-settings --remove-firewall --full
        assert_success
        assert_output_contains "Leftovers removed"
        assert_equal "$(snapshot)" "$before"
        assert_called "$rt rm -f mongodb"
        assert_equal "$(grep -E ' rm ' "$STUB_LOG" | grep -v mongodb)" ""
        refute_called "rmi"
        refute_called "prune"
        refute_called "system reset"
        refute_called "ufw"
    done
}

@test "reset: --leftovers declined changes nothing" {
    local before
    server podman
    old_stack
    before=$(snapshot)
    fake_gum n
    run reset --leftovers
    assert_success
    assert_output_contains "Aborted."
    assert_equal "$(snapshot)" "$before"
    assert_equal "$(changes)" ""
}

@test "reset: --leftovers asks about each volume after the items" {
    server podman
    old_stack
    # Remove the items, skip the backup, delete the volume.
    fake_gum y n y
    run reset --leftovers
    assert_success
    assert_called "podman volume rm mongodb-data"
}

@test "reset: --leftovers with none says so" {
    server podman
    run reset --leftovers
    assert_success
    assert_output_contains "No leftovers of removed stacks"
    assert_equal "$(changes)" ""
}

@test "reset: without the runtime, only leftover files are removed" {
    server podman
    old_stack
    unstub podman
    run reset --yes --leftovers
    assert_success
    assert_output_contains "isn't installed, so only the files above can be removed"
    [ ! -e "$QUADLET_DIR/mongodb.volume" ]
    [ -e "$QUADLET_DIR/ailab-postgres.container" ]
    refute_called "podman rm"
}

# ── reset.sh: stacks parked on the inactive runtime ───────────

# An inactive runtime that holds one volume and nothing else.
leftover_volume_on() {
    fake_runtime "$1" "" 'case "$1 $2" in
    "volume ls") echo ailab-ollama-data ;;
    "container inspect"|"network inspect"|"volume inspect") exit 1 ;;
esac'
}

# Docker active (rootless), with llm parked on Podman.
parked_on_podman() {
    server docker
    leftover_volume_on podman
    # No Podman unit is active or enabled.
    stub systemctl 'case "${2:-}" in is-active|is-enabled) exit 1 ;; esac'
    mkdir -p "$HOME/.config/ai-engineering-lab/parked/podman/llm"
    cp "$REPO_ROOT/quadlets/llm"/* "$HOME/.config/ai-engineering-lab/parked/podman/llm/"
}

@test "reset: stacks parked on the inactive runtime are listed and removed" {
    parked_on_podman
    run reset --dry-run
    assert_output_contains "On Podman (inactive)"
    assert_output_contains "LLM gateway (Ollama + LiteLLM) (containers"
    : > "$STUB_LOG"
    run reset --yes
    assert_success
    assert_called "podman volume rm ailab-ollama-data"
    refute_called "podman volume rm ailab-postgres-data"
    [ ! -e "$HOME/.config/ai-engineering-lab/parked/podman/llm" ]
    assert_equal "$(cat "$(conf_file)" | head -n 1)" 'RUNTIME="docker"'
}

@test "reset: --leftovers leaves parked stacks alone" {
    parked_on_podman
    old_stack docker
    run reset --yes --leftovers
    assert_success
    refute_called "podman volume rm"
    [ -d "$HOME/.config/ai-engineering-lab/parked/podman/llm" ]
}

# Podman active, Docker installed but stopped, holding a volume of one stack.
stopped_docker() {
    server podman
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    write_conf 'DOCKER_MODE="rootless"'
    leftover_volume_on docker
    # Starting the daemon creates its socket.
    stub systemctl "sock='$XDG_RUNTIME_DIR/docker.sock'"'
case "$*" in
    "--user list-unit-files --no-legend docker.service") echo "docker.service disabled" ;;
    "--user is-active --quiet docker.service") exit 3 ;;
    "--user start docker.service")
        mkdir -p "${sock%/*}"
        perl -MIO::Socket::UNIX -e "IO::Socket::UNIX->new(Local => \$ARGV[0], Listen => 1)" "$sock" ;;
esac'
}

@test "reset: a stopped inactive runtime is started for the cleanup, then stopped" {
    stopped_docker
    run reset --yes
    assert_success
    assert_called "systemctl --user start docker.service"
    assert_called "docker volume rm ailab-ollama-data"
    assert_equal "$(grep '^systemctl' "$STUB_LOG" | tail -n 1)" "systemctl --user stop docker.service"
    refute_called "systemctl --user enable"
}

@test "reset: a dry run doesn't start a stopped inactive runtime" {
    stopped_docker
    run reset --dry-run
    assert_success
    assert_output_contains "Docker (inactive) is stopped"
    refute_called "systemctl --user start"
}

@test "reset: an inactive runtime holding nothing of the lab's doesn't stop completion" {
    server docker
    fake_runtime podman "" 'case "$1 $2" in
    "volume ls") echo my-volume ;;
    "container inspect"|"network inspect"|"volume inspect") exit 1 ;;
esac'
    stub systemctl 'case "${2:-}" in is-active|is-enabled) exit 1 ;; esac'
    run reset --yes
    assert_success
    assert_output_contains "Uninstall / reset complete"
    refute_output_contains "(inactive)"
    refute_called "podman volume rm"
}

# The active runtime's stacks went, and the run says what it couldn't check.
assert_inactive_unchecked() {  # assert_inactive_unchecked <runtime name>
    assert_failure 1
    assert_output_contains "$1 (inactive) couldn't be checked"
    assert_output_contains "Uninstall / reset incomplete"
    refute_output_contains "Uninstall / reset complete"
}

@test "reset: an inactive runtime that can't be started ends the reset in error" {
    stopped_docker
    stub systemctl 'case "$*" in
    "--user list-unit-files --no-legend docker.service") echo "docker.service disabled" ;;
    "--user is-active --quiet docker.service") exit 3 ;;
    "--user start docker.service") exit 1 ;;
esac'
    mkdir -p "$(compose_dir)/llm"
    cp "$REPO_ROOT/compose/llm/compose.yaml" "$(compose_dir)/llm/"
    run reset --yes
    assert_inactive_unchecked Docker
    assert_output_contains "couldn't be started"
    # Its definitions are named and kept; the active runtime's stacks still go.
    assert_output_contains "$(compose_dir)/llm"
    [ -f "$(compose_dir)/llm/compose.yaml" ]
    assert_called "podman volume rm ailab-postgres-data"
    refute_called "docker volume rm"
    # Anything the failed start left running is stopped again.
    assert_called "systemctl --user stop docker.service"
}

@test "reset: an inactive runtime that doesn't answer ends the reset in error" {
    local body
    # Nothing answers; or only the volumes can't be listed.
    for body in 'exit 125' 'case "$1 $2" in "volume ls") exit 125 ;; esac'; do
        rm -rf "$HOME/.config" "$(world)" "$BATS_TEST_TMPDIR/xdg"
        parked_on_podman
        fake_runtime podman "" "$body"
        : > "$STUB_LOG"
        run reset --yes
        assert_inactive_unchecked Podman
        assert_output_contains "$HOME/.config/ai-engineering-lab/parked/podman/llm"
        [ -f "$HOME/.config/ai-engineering-lab/parked/podman/llm/ailab-litellm.container" ]
        assert_called "docker volume rm ailab-postgres-data"
        refute_called "podman volume rm"
    done
}

@test "reset: with nothing parked, an unanswered query still isn't 'nothing there'" {
    parked_on_podman
    rm -rf "$HOME/.config/ai-engineering-lab/parked"
    fake_runtime podman "" 'exit 125'
    run reset --yes
    assert_inactive_unchecked Podman
}

@test "reset: the unchecked inactive runtime is named before the confirmation" {
    parked_on_podman
    fake_runtime podman "" 'exit 125'
    fake_gum n
    GUM_CHOICE="$LAB_ONLY" run reset
    assert_success
    assert_output_contains "Podman (inactive) couldn't be checked"
    assert_output_contains "Aborted."
    assert_equal "$(changes)" ""
}

@test "reset: --dry-run names an inactive runtime it can't check and changes nothing" {
    local before
    parked_on_podman
    fake_runtime podman "" 'exit 125'
    before=$(snapshot)
    : > "$STUB_LOG"
    run reset --dry-run
    assert_success
    assert_output_contains "Podman (inactive) couldn't be checked"
    assert_output_contains "$HOME/.config/ai-engineering-lab/parked/podman/llm"
    assert_output_contains "Dry run — nothing was changed."
    assert_equal "$(changes)" ""
    assert_equal "$(snapshot)" "$before"
}

@test "reset: --leftovers ignores an inactive runtime that doesn't answer" {
    parked_on_podman
    fake_runtime podman "" 'exit 125'
    old_stack docker
    run reset --yes --leftovers
    assert_success
    refute_output_contains "(inactive)"
}

# A stopped daemon can leave its socket file behind (rootful Docker's stays),
# so the socket alone doesn't mean it's running.
stale_socket_docker() {
    stopped_docker
    fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    local up="$BATS_TEST_TMPDIR/docker-up"
    fake_runtime docker "" "[ -e '$up' ] || exit 1"'
case "$1 $2" in
    "volume ls") echo ailab-ollama-data ;;
    "container inspect"|"network inspect"|"volume inspect") exit 1 ;;
esac'
    stub systemctl "up='$up'"'
case "$*" in
    "--user list-unit-files --no-legend docker.service") echo "docker.service disabled" ;;
    "--user is-active --quiet docker.service") exit 3 ;;
    "--user start docker.service") touch "$up" ;;
esac'
}

@test "reset: a stopped inactive runtime with a socket left behind is still started" {
    stale_socket_docker
    run reset --dry-run
    assert_success
    assert_output_contains "Docker (inactive) is stopped"
    refute_called "systemctl --user start"
    : > "$STUB_LOG"
    run reset --yes
    assert_success
    assert_called "systemctl --user start docker.service"
    assert_called "docker volume rm ailab-ollama-data"
    assert_equal "$(grep '^systemctl' "$STUB_LOG" | tail -n 1)" "systemctl --user stop docker.service"
}

# ── reset.sh: an active runtime that can't be queried ─────────

@test "reset: an unreachable runtime stops every real run before anything is removed" {
    local c args before
    for c in "${UNREACHABLE[@]}"; do
        unreachable "$c"
        firewall
        before=$(snapshot)
        for args in "--yes" "--yes --full --wipe-settings --remove-firewall" "--yes --leftovers" "--leftovers" ""; do
            run reset $args
            assert_failure 1
            assert_output_contains "$reason"
            assert_output_contains "Nothing was removed."
            refute_output_contains "Uninstall / reset complete"
            refute_output_contains "Leftovers removed"
        done
        assert_equal "$c: $(changes)" "$c: "
        assert_equal "$(snapshot)" "$before"
    done
}

@test "reset: an unreachable runtime and nothing deployed isn't a complete reset" {
    server docker
    rm -rf "$(compose_dir)" "$XDG_RUNTIME_DIR/docker.sock"
    fake_runtime docker "" 'exit 1'
    run reset --yes
    assert_failure 1
    refute_output_contains "Uninstall / reset complete"
}

@test "reset: --dry-run still works when the runtime can't be queried" {
    local c before
    for c in "${UNREACHABLE[@]}"; do
        unreachable "$c"
        before=$(snapshot)
        run reset --dry-run
        assert_success
        assert_output_contains "$reason"
        assert_output_contains "aren't listed below"
        assert_output_contains "mongodb"
        assert_output_contains "$(env_file)"
        refute_output_contains " ailab-postgres-data"$'\n'
        assert_output_contains "Dry run — nothing was changed."
        run reset --dry-run --leftovers
        assert_success
        assert_output_contains "mongodb"
        assert_equal "$c: $(changes)" "$c: "
        assert_equal "$(snapshot)" "$before"
    done
}

@test "reset: an unreachable runtime leaves a stopped inactive one stopped" {
    stopped_docker
    fake_runtime podman "" 'exit 125'
    run reset --yes
    assert_failure 1
    refute_called "systemctl --user start"
}

# ── Known bugs ────────────────────────────────────────────────

@test "reset: a quadlet the user wrote survives" {
    local args
    server podman
    old_stack
    printf '[Container]\nContainerName=my-app\n' > "$QUADLET_DIR/my-app.container"
    exists container my-app
    for args in "--yes --leftovers" "--yes"; do
        run reset $args
        assert_success
        [ -f "$QUADLET_DIR/my-app.container" ]
        refute_output_contains "my-app"
    done
    [ ! -e "$QUADLET_DIR/mongodb.container" ]
    refute_called "stop my-app.service"
    refute_called "rm -f my-app"
}

@test "reset: an absent helper image doesn't cut the reset short" {
    server podman
    old_stack
    touch "$(world)/no-helper"
    run reset --yes
    assert_success
    assert_called "podman volume rm ailab-postgres-data"
}
