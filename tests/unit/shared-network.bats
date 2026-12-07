#!/usr/bin/env bats
# The network the stacks share: who joins it, how one stack's address is chosen,
# and that it outlives single stacks.
#
# Single-quoted code runs later, in a stub or in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

endpoint() { lib 'lab_endpoint "$@"' "$@"; }

# A runtime whose `container inspect` answers with these networks.
on_networks() { fake_runtime "$1" "" "case \"\$1 \$2\" in 'container inspect') echo '$2' ;; esac"; }

@test "every service another stack calls is on the shared network, in both definitions" {
    local pair stack svc
    for pair in postgresql/postgresql postgresql/cloudbeaver object-storage/garage llm/litellm \
        jupyter/jupyter dashboard/dashboard monitoring/grafana monitoring/prometheus caddy-proxy/caddy-proxy; do
        stack=${pair%/*} svc=${pair#*/}
        assert_file_contains "$REPO_ROOT/quadlets/$stack/$svc.container" 'Network=ai-engineering-lab.network'
        run awk -v s="  $svc:" '/^  [^ ]/ { on = ($0 == s) } on && /^      - lab$/ { found = 1 } END { exit !found }' \
            "$REPO_ROOT/compose/$stack/compose.yaml"
        assert_success
    done
}

@test "a service here is reached by container name, installed or not" {
    podman_host
    on_networks podman 'postgresql ai-engineering-lab'
    run endpoint postgresql postgresql 5432 5432
    assert_output postgresql:5432
    fake_runtime podman "" '[ "$1 $2" != "container inspect" ]'
    run endpoint dashboard dashboard 80 8090
    assert_output dashboard:80
}

@test "a container from before the shared network is reached through the host" {
    podman_host
    on_networks podman 'postgresql'
    run endpoint postgresql postgresql 5432 5432
    assert_output host.containers.internal:5432
}

@test "a stack on another server is reached at that server's address" {
    podman_host
    write_conf 'DEPLOYMENT_MODE="multi"' 'THIS_SERVER="here"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 1' 'server here 10.0.0.1 me /repo' 'server there 10.0.0.2 me /repo' \
        'stack postgresql there' 'stack llm here' > "$HOME/.config/ai-engineering-lab/servers"
    run endpoint postgresql postgresql 5432 5432
    assert_output 10.0.0.2:5432
    fake_runtime podman "" '[ "$1 $2" != "container inspect" ]'
    run endpoint llm litellm 4000 4000
    assert_output litellm:4000
}

@test "docker: compose up creates the shared network first" {
    rootless_docker_host
    fake_runtime docker "" '[ "$1 $2" != "network inspect" ]'
    run lib 'compose_cmd llm up -d'
    assert_success
    assert_called 'docker network create ai-engineering-lab'
    run grep -n 'network create\|compose' "$STUB_LOG"
    assert_output_contains 'network create'
}

@test "removing a stack keeps the shared network and its quadlet" {
    podman_host
    run lib 'destroy_stack --no-confirm llm'
    refute_called 'network rm ai-engineering-lab'
    [ -f "$QUADLET_DIR/ai-engineering-lab.network" ]
}

@test "the shared quadlet is not a leftover" {
    podman_host
    run lib 'leftover_definitions'
    assert_success
    assert_output ""
}

@test "podman: staging a stack deploys the shared quadlet" {
    use_runtime podman
    run lib 'stage_stack llm'
    assert_success
    [ -f "$QUADLET_DIR/ai-engineering-lab.network" ]
}
