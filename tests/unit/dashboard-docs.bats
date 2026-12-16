#!/usr/bin/env bats
# The pages the dashboard shows: one guide and one access page per stack.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

@test "every stack has a guide and an access page for macOS and Windows" {
    local stack stacks
    stacks=$(lib 'printf "%s\n" "${STACK_ORDER[@]}"')
    for stack in $stacks; do
        [ -f "$REPO_ROOT/docs/stacks/$stack.md" ] || _fail "docs/stacks/$stack.md is missing"
        grep -qx '## macOS' "$REPO_ROOT/docs/access/$stack.md" || _fail "$stack: no macOS section"
        grep -qx '## Windows' "$REPO_ROOT/docs/access/$stack.md" || _fail "$stack: no Windows section"
    done
}

@test "seeding the dashboard sends docs/ into the volume" {
    # The real container reads the whole archive; the fake has to too.
    use_runtime podman
    fake_runtime podman "" 'cat > /dev/null'
    run lib '_dashboard_write_docs'
    assert_success
    assert_called "ailab-dashboard-app:/v:Z"
    assert_called "/v/docs.new"
}
