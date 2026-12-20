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

@test "every service another stack calls is on the shared network," {
    local pair stack svc
    for pair in postgres/postgres postgres/pgadmin object-storage/garage llm/litellm \
        jupyter/jupyter dashboard/dashboard; do
        stack=${pair%/*} svc=ailab-${pair#*/}
        run awk -v s="  $svc:" '/^  [^ ]/ { on = ($0 == s) } on && /^      - lab$/ { found = 1 } END { exit !found }' \
            "$REPO_ROOT/compose/$stack/compose.yaml"
        assert_success
    done
}

@test "a service here is reached by container name, installed or not" {
    rootless_docker_host
    on_networks docker 'ailab-postgres ailab-net'
    run endpoint postgres ailab-postgres 5432 5432
    assert_output ailab-postgres:5432
    fake_runtime docker "" '[ "$1 $2" != "container inspect" ]'
    run endpoint dashboard ailab-dashboard 80 8090
    assert_output ailab-dashboard:80
}

@test "a container from before the shared network is reached through the host" {
    rootless_docker_host
    on_networks docker 'ailab-postgres'
    run endpoint postgres ailab-postgres 5432 5432
    assert_output host.containers.internal:5432
}

@test "a stack on another server is reached at that server's address" {
    rootless_docker_host
    write_conf 'DEPLOYMENT_MODE="multi"' 'THIS_SERVER="here"'
    mkdir -p "$HOME/.config/ai-engineering-lab"
    printf '%s\n' 'serial 1' 'server here 10.0.0.1 me /repo' 'server there 10.0.0.2 me /repo' \
        'stack postgres there' 'stack llm here' > "$HOME/.config/ai-engineering-lab/servers"
    run endpoint postgres ailab-postgres 5432 5432
    assert_output 10.0.0.2:5432
    fake_runtime docker "" '[ "$1 $2" != "container inspect" ]'
    run endpoint llm ailab-litellm 4000 4000
    assert_output ailab-litellm:4000
}

@test "docker: compose up creates the shared network first" {
    rootless_docker_host
    fake_runtime docker "" '[ "$1 $2" != "network inspect" ]'
    run lib 'compose_cmd llm up -d'
    assert_success
    assert_called 'docker network create ailab-net'
    run grep -n 'network create\|compose' "$STUB_LOG"
    assert_output_contains 'network create'
}

@test "docker: compose create also creates the shared network first" {
    rootless_docker_host
    fake_runtime docker "" '[ "$1 $2" != "network inspect" ]'
    run lib 'compose_cmd postgres create --quiet-pull'
    assert_success
    assert_called 'docker network create ailab-net'
}

@test "removing a stack keeps the shared network" {
    rootless_docker_host
    run lib 'destroy_stack --no-confirm llm'
    refute_called 'network rm ailab-net'
}

@test "the shared network is not a leftover" {
    rootless_docker_host
    run lib 'leftover_definitions'
    assert_success
    assert_output ""
}
