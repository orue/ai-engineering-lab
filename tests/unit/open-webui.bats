#!/usr/bin/env bats
# The open-webui stack file: what reaches the container from .env.
# cspell:words webui

load ../helpers

setup() { sandbox_setup; }

@test "open-webui.env is made from .env, kept private, and empty before setup" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'load_config() { :; }
        lab_endpoint() { [ "$*" = "llm ailab-litellm 4000 4000" ] && echo "ailab-litellm:4000"; }
        d=$(mktemp -d)
        write_open_webui_env "$d"; [ -e "$d/open-webui.env" ] && [ ! -s "$d/open-webui.env" ] && echo empty-before-setup
        mkdir -p "$(dirname "$AI_ENGINEERING_LAB_ENV_FILE")"
        printf "%s\n" WEBUI_SECRET_KEY=ws LITELLM_MASTER_KEY=sk-master POSTGRES_PASSWORD=pg \
            > "$AI_ENGINEERING_LAB_ENV_FILE"
        write_open_webui_env "$d"
        stat -c %a "$d/open-webui.env"
        cat "$d/open-webui.env"'
    assert_success
    assert_output_contains "empty-before-setup"
    assert_output_contains "600"
    assert_output_contains "WEBUI_SECRET_KEY=ws"
    assert_output_contains "OPENAI_API_BASE_URL=http://ailab-litellm:4000/v1"
    assert_output_contains "OPENAI_API_KEY=sk-master"
    # Only what it needs: no other secret from .env.
    refute_output_contains "POSTGRES_PASSWORD"
}

@test "open-webui calls the gateway across servers" {
    # shellcheck disable=SC2016  # code for lib's shell
    run lib 'printf "%s\n" "${CROSS_CALLS[@]}"; echo "deps=${STACK_DEPENDS[open-webui]}"'
    assert_success
    assert_output_contains "open-webui llm 4000"
    assert_output_contains "deps=llm"
}
