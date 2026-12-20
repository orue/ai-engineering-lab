#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031  # snippets expand in the library shell; bats subshells
# The menu's runtime entries and header: Docker is the only runtime, so the
# MENU has no Podman, switch or status entries, rt_setup shows until Docker is
# recorded and installed, and the header names only Docker.

load ../helpers

setup() {
    sandbox_setup
    no_stack_files
    MENU_SCRIPT="$REPO_ROOT/ai-engineering-lab.sh"
}

# menu_shown <key> — run menu_entry_shown for the key; prints shown or hidden.
menu_shown() {
    local defs
    defs=$(fns ai-engineering-lab.sh menu_entry_shown runtime_removable)
    run lib "$defs"'
load_config || true
if menu_entry_shown "$1"; then echo shown; else echo hidden; fi' "$1"
}

# header_runtime — what the header's Runtime row would print for this host.
header_runtime() {
    local defs
    defs=$(fns ai-engineering-lab.sh collect_header_info hv_runtime)
    run lib "$defs"'
load_config || true
G_DOT="*" G_SEP=" | " RT_STATUS=ok STATES_KNOWN=true
GREEN="" YELLOW="" RED="" DIM="" BOLD="" NC=""
HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE=""
hseg() { printf "%s" "$2"; }
collect_header_info >/dev/null 2>&1 || true
_HROOM=200
hv_runtime'
}

# ── The MENU array ────────────────────────────────────────────

@test "menu: the Podman, switch, status, activate and rollback entries are gone" {
    local key
    for key in rt_status rt_install_podman rt_install_docker rt_switch rt_activate rt_rollback; do
        run grep -E "^[[:space:]]*\"$key\|" "$MENU_SCRIPT"
        assert_failure
    done
}

@test "menu: the setup, check, update and remove entries are still there" {
    local key
    for key in rt_setup rt_check rt_update rt_remove; do
        run grep -E "^[[:space:]]*\"$key\|" "$MENU_SCRIPT"
        assert_success
    done
}

@test "menu: every rt_ key in MENU has a case handler in the script" {
    local keys key defs
    keys=$(grep -oE '^[[:space:]]*"rt_[a-z_]+\|' "$MENU_SCRIPT" | tr -d ' "|')
    [ -n "$keys" ]
    defs=$(cat "$MENU_SCRIPT")
    for key in $keys; do
        grep -qE "(^|[[:space:]|])$key\)" <<< "$defs" || _fail "no handler for $key"
    done
}

# The mentions allowed are the header's row and hint for a server whose conf
# still says RUNTIME=podman (the "unsupported" status), and comments saying so.
@test "menu: the script mentions Podman only to say it is no longer supported, and never quadlets" {
    run bash -c 'grep -inE "podman|quadlet" "$1" | grep -vE "Podman no longer supported|Podman \(unsupported\)|RUNTIME=podman"' _ "$MENU_SCRIPT"
    assert_failure
}

@test "menu: the script doesn't call the removed runtime scripts or pass --runtime" {
    run grep -nE 'setup-podman\.sh|switch-runtime\.sh|runtime-status\.sh|--runtime' "$MENU_SCRIPT"
    assert_failure
}

# ── menu_entry_shown ──────────────────────────────────────────

@test "menu: rt_setup is shown before any runtime is recorded" {
    menu_shown rt_setup
    assert_success
    assert_output "shown"
}

@test "menu: rt_setup is shown when Docker is recorded but not installed" {
    write_conf 'RUNTIME="docker"' 'DOCKER_MODE="rootful"'
    menu_shown rt_setup
    assert_success
    assert_output "shown"
}

@test "menu: rt_setup is hidden when Docker is recorded and installed" {
    docker_host
    menu_shown rt_setup
    assert_success
    assert_output "hidden"
}

@test "menu: rt_check and rt_update are hidden before a runtime is recorded" {
    menu_shown rt_check
    assert_output "hidden"
    menu_shown rt_update
    assert_output "hidden"
}

@test "menu: rt_check and rt_update are shown once Docker is recorded" {
    docker_host
    menu_shown rt_check
    assert_output "shown"
    menu_shown rt_update
    assert_output "shown"
}

@test "menu: rt_remove is hidden when no runtime is recorded" {
    menu_shown rt_remove
    assert_output "hidden"
}

@test "menu: rt_remove is shown while Docker is installed and recorded" {
    docker_host
    menu_shown rt_remove
    assert_output "shown"
}

# ── The header's Runtime row ──────────────────────────────────

@test "header: the runtime row is empty before setup" {
    header_runtime
    assert_success
    assert_output ""
}

@test "header: with Docker set up it shows Docker and no second runtime" {
    docker_host
    header_runtime
    assert_success
    assert_output_contains "Docker"
    case "${output,,}" in *podman*) _fail "header mentions Podman: $output" ;; esac
    case "$output" in *"not installed"*) _fail "header lists a second runtime: $output" ;; esac
}

# ── RUNTIME=podman: unsupported, shown in red, nothing to set up ──

# header_runtime with colors on: hseg prints its color first, and RED is a
# visible marker, so the dot's color can be told apart.
header_runtime_colored() {
    local defs
    defs=$(fns ai-engineering-lab.sh collect_header_info hv_runtime)
    run lib "$defs"'
load_config || true
G_DOT="*" G_SEP=" | " RT_STATUS=unsupported STATES_KNOWN=false
GREEN="<green>" YELLOW="<yellow>" RED="<red>" DIM="" BOLD="" NC=""
HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE=""
hseg() { printf "%s%s" "$1" "$2"; }
collect_header_info >/dev/null 2>&1 || true
_HROOM=200
hv_runtime'
}

@test "header: RUNTIME=podman shows the unsupported state in red, not Docker" {
    write_conf 'RUNTIME="podman"'
    fake_runtime docker
    header_runtime_colored
    assert_output_contains "<red>*"
    assert_output_contains "unsupported"
    refute_output_contains "<green>"
    refute_output_contains "<yellow>"
    refute_output_contains "Docker"
}

@test "header: RUNTIME=podman without Docker installed is the same unsupported row" {
    write_conf 'RUNTIME="podman"'
    header_runtime_colored
    assert_output_contains "<red>*"
    assert_output_contains "unsupported"
    refute_output_contains "not installed"
}

@test "menu: rt_setup is hidden with RUNTIME=podman, installed Docker or not" {
    write_conf 'RUNTIME="podman"'
    menu_shown rt_setup
    assert_output "hidden"
    fake_runtime docker
    menu_shown rt_setup
    assert_output "hidden"
}

@test "menu: with RUNTIME=podman the entries that open the menu or explain the record are still shown" {
    write_conf 'RUNTIME="podman"'
    menu_shown rt_check
    assert_output "shown"
    menu_shown help
    assert_output "shown"
    menu_shown quit
    assert_output "shown"
}

# rt_check_menu with ui_confirm and run_runtime_setup replaced by markers.
check_runtime_menu() {
    local defs
    defs=$(fns ai-engineering-lab.sh rt_check_menu check_prerequisites)
    run lib "$defs"'
load_config || true
ui_confirm() { echo "ASKED: $1"; return 0; }
run_runtime_setup() { echo "SETUP RAN"; }
validate_env() { :; }
rt_check_menu'
}

@test "Check / repair with RUNTIME=podman shows the problem and asks nothing" {
    write_conf 'RUNTIME="podman"'
    fake_runtime docker
    check_runtime_menu
    assert_success
    assert_output_contains "Podman is no longer supported"
    refute_output_contains "ASKED"
    refute_output_contains "repair"
    refute_output_contains "SETUP RAN"
}

@test "Check / repair with RUNTIME=podman doesn't call Docker" {
    write_conf 'RUNTIME="podman"'
    fake_runtime docker
    check_runtime_menu
    refute_called "docker info"
    refute_called "docker compose"
}

@test "Check / repair still asks the repair question for a recorded Docker" {
    docker_host
    stub loginctl 'echo Linger=yes'
    check_runtime_menu
    assert_output_contains "ASKED: Run the Docker setup script to repair it?"
    assert_output_contains "SETUP RAN"
}

# The header row is built under `set -e`: a runtime row with no mode (as for
# the unsupported record) must not abort the menu.
@test "header: the unsupported Runtime row is built with the real hdr_row under set -e" {
    write_conf 'RUNTIME="podman"'
    local defs
    defs=$(fns ai-engineering-lab.sh collect_header_info hv_runtime hseg hrep hdr_row)
    run lib "$defs"'
load_config || true
G_DOT="*" G_ELL="~" RT_STATUS=unsupported STATES_KNOWN=false
GREEN="" YELLOW="" RED="" DIM="" BOLD="" NC=""
HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE=""
collect_header_info >/dev/null 2>&1 || true
hdr_row 60 Runtime hv_runtime
echo "row: $ROW_TEXT"'
    assert_success
    assert_output_contains "row: Runtime  * Podman (unsupported)"
}

@test "header: a working Docker Runtime row too narrow for the mode is built under set -e" {
    docker_host
    local defs
    defs=$(fns ai-engineering-lab.sh collect_header_info hv_runtime hseg hrep hdr_row)
    run lib "$defs"'
load_config || true
G_DOT="*" G_ELL="~" RT_STATUS=ok STATES_KNOWN=true
GREEN="" YELLOW="" RED="" DIM="" BOLD="" NC=""
HI_RT_TEXT="" HI_RT_DOT="" HI_RT_MODE=""
collect_header_info >/dev/null 2>&1 || true
# Too narrow for the mode, wide enough for the text.
HI_RT_MODE="rootless"
set -e
hdr_row $((9 + 2 + ${#HI_RT_TEXT} + 1)) Runtime hv_runtime
echo "row: $ROW_TEXT"
echo "status: $?"'
    assert_success
    assert_output_contains "row: Runtime  * Docker"
    refute_output_contains "rootless"
    assert_output_contains "status: 0"
}
