#!/usr/bin/env bats
# The stack catalog: the metadata arrays, the tier and dependency helpers,
# catalog.sh's JSON, and start-fresh.sh's dry run. Nothing is faked except the
# runtime: these tests read the repo's own files.
#
# Single-quoted code runs later, in lib's shell.
# shellcheck disable=SC2016

load ../helpers

setup() { sandbox_setup; }

PHASES="1-sql 2-data 3-llm 4-agents 5-observability 6-mlops"

# ── The catalog arrays ────────────────────────────────────────

@test "every catalog stack has every catalog field" {
    run lib '
        for s in $(catalog_stacks); do
            for a in STACK_TIER STACK_RAM_MB STACK_PHASE STACK_ROLE STACK_SKILLS \
                     STACK_CLOUD_EQUIV STACK_DOCS_URL STACK_SUMMARY; do
                declare -n ref=$a
                [ -n "${ref[$s]:-}" ] || echo "$a[$s] is missing"
                unset -n ref
            done
        done'
    assert_success
    assert_output ""
}

@test "tiers, phases, roles and RAM have valid values" {
    run lib '
        for s in $(catalog_stacks); do
            case "${STACK_TIER[$s]}" in minimum|recommended|optional) ;; *) echo "$s tier ${STACK_TIER[$s]}" ;; esac
            case "${STACK_ROLE[$s]}" in data|ai|platform) ;; *) echo "$s role ${STACK_ROLE[$s]}" ;; esac
            case " $1 " in *" ${STACK_PHASE[$s]} "*) ;; *) echo "$s phase ${STACK_PHASE[$s]}" ;; esac
            [[ "${STACK_RAM_MB[$s]}" =~ ^[0-9]+$ ]] || echo "$s ram ${STACK_RAM_MB[$s]}"
            case "${STACK_DOCS_URL[$s]}" in https://*) ;; *) echo "$s docs ${STACK_DOCS_URL[$s]}" ;; esac
        done' "$PHASES"
    assert_success
    assert_output ""
}

@test "dependencies name known stacks, and the catalog has no cycle" {
    run lib '
        for s in $(catalog_stacks); do
            for d in $(printf %s "${STACK_DEPENDS[$s]:-}" | tr , " "); do
                [[ " $(catalog_stacks | tr "\n" " ") " == *" $d "* ]] || echo "$s needs unknown $d"
            done
        done
        stack_deps_resolved $(catalog_stacks) > /dev/null || echo cycle'
    assert_success
    assert_output ""
}

@test "planned stacks are not installable and not in STACK_ORDER" {
    run lib 'for s in "${PLANNED_STACKS[@]}"; do
        [[ " ${STACK_ORDER[*]} " != *" $s "* ]] || echo "$s is in STACK_ORDER"
        [ -z "${STACK_SCRIPTS[$s]:-}" ] || echo "$s has a script"
        [ -n "${PLANNED_STACK_NAMES[$s]:-}" ] || echo "$s has no name"
    done'
    assert_success
    assert_output ""
}

# ── Tiers and RAM ─────────────────────────────────────────────

@test "Tier 1 is the five stacks, in menu order" {
    run lib 'stacks_in_tier minimum'
    assert_success
    assert_output "postgresql
object-storage
llm
jupyter
dashboard"
}

@test "caddy-proxy is optional and nothing optional is pre-selected" {
    run lib 'stack_tier caddy-proxy; AI_ENGINEERING_LAB_HOST_RAM_MB=64000 stacks_preselected | grep -c caddy-proxy || true'
    assert_output "optional
0"
}

@test "pre-selection: Tier 1 always, Tier 2 from 24 GB" {
    run lib 'AI_ENGINEERING_LAB_HOST_RAM_MB=16000 stacks_preselected | tr "\n" " "'
    assert_output "postgresql object-storage llm jupyter dashboard "
    run lib 'AI_ENGINEERING_LAB_HOST_RAM_MB=24000 stacks_preselected | tr "\n" " "'
    assert_output "postgresql object-storage llm jupyter dashboard monitoring "
}

@test "Tier 1 fits in 12 GB by the catalog's own estimate" {
    run lib 'stacks_ram_total $(stacks_in_tier minimum)'
    assert_success
    [ "$output" -le 12288 ]
}

@test "host RAM comes from /proc/meminfo unless overridden" {
    run lib 'AI_ENGINEERING_LAB_HOST_RAM_MB=2048 host_ram_mb'
    assert_output 2048
    run lib 'host_ram_mb'
    assert_success
    [[ "$output" =~ ^[0-9]+$ ]]
}

# ── Dependency order ──────────────────────────────────────────

@test "dependencies come first, then menu order" {
    run lib 'stack_deps_resolved jupyter dashboard | tr "\n" " "'
    assert_success
    assert_output "postgresql llm jupyter dashboard "
}

@test "a stack named twice or with its dependency listed is resolved once" {
    run lib 'stack_deps_resolved llm llm postgresql | tr "\n" " "'
    assert_output "postgresql llm "
}

@test "stack_deps_missing names what a selection lacks" {
    run lib 'stack_deps_missing jupyter | tr "\n" " "'
    assert_output "postgresql llm "
    run lib 'stack_deps_missing postgresql llm jupyter'
    assert_output ""
}

@test "a dependency cycle is an error" {
    run lib 'STACK_DEPENDS[postgresql]=jupyter; stack_deps_resolved jupyter'
    assert_failure
    assert_output_contains "Dependency cycle"
}

@test "an unknown stack is an error" {
    run lib 'stack_deps_resolved nonsense'
    assert_failure
    assert_output_contains "Unknown stack 'nonsense'"
}

# ── catalog.sh ────────────────────────────────────────────────

# Succeeds when stdin is one valid JSON document (perl's recursive pattern;
# the test image has neither jq nor python).
json_valid() {
    perl -0777 -ne '
        my $re = qr/(?(DEFINE)
            (?<json>\s*(?:(?&obj)|(?&arr)|(?&str)|(?&num)|true|false|null)\s*)
            (?<obj>\{(?:(?&pair)(?:,(?&pair))*)?\s*\})
            (?<pair>\s*(?&str)\s*:(?&json))
            (?<arr>\[(?:(?&json)(?:,(?&json))*)?\s*\])
            (?<str>"(?:[^"\\\x00-\x1f]|\\["\\\/bfnrt]|\\u[0-9a-fA-F]{4})*")
            (?<num>-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?))
            \A(?&json)\z/x;
        exit($_ =~ $re ? 0 : 1);'
}

@test "catalog.sh prints valid JSON with every stack" {
    run run_script catalog.sh
    assert_success
    printf '%s' "$output" | json_valid
    local stack
    for stack in $(lib 'catalog_stacks'); do
        assert_output_contains "\"key\":\"$stack\""
    done
    assert_output_contains '"status":"planned"'
    assert_output_contains '"port":8978'
}

@test "JSON escaping handles quotes, backslashes and control characters" {
    cat > "$BATS_TEST_TMPDIR/esc.sh" <<'EOS'
source "$REPO_ROOT/scripts/lib-ai-engineering-lab.sh"
json_str 'a"b\c'
printf '\n'
json_str "$(printf 'q"\\\t\001')"
EOS
    run bash "$BATS_TEST_TMPDIR/esc.sh"
    assert_success
    printf '%s' "$output" | grep -qF '"a\"b\\c"'
    printf '%s' "$output" | grep -qF '"q\"\\\t "'
}

@test "catalog.sh writes a file outside the repo and refuses one inside" {
    local out="$BATS_TEST_TMPDIR/out/catalog.json"
    mkdir -p "$(dirname "$out")"
    run run_script catalog.sh "$out"
    assert_success
    json_valid < "$out"
    run run_script catalog.sh "$REPO_ROOT/catalog.json"
    assert_failure
    assert_output_contains "refusing to write inside the repository"
    [ ! -e "$REPO_ROOT/catalog.json" ]
}

# ── start-fresh.sh ────────────────────────────────────────────

@test "start fresh --dry-run changes nothing and names the plan" {
    podman_host
    stub systemctl 'case "$*" in *"show -p"*) printf "Id=postgresql.service\nLoadState=loaded\nActiveState=active\n\n" ;; esac'
    local before
    before=$(snapshot)
    run run_script start-fresh.sh --dry-run
    assert_success
    assert_output_contains "PostgreSQL + CloudBeaver"
    assert_output_contains "Dry run: nothing was changed"
    assert_output_contains "install: postgresql object-storage llm jupyter dashboard"
    assert_equal "$(snapshot)" "$before"
    refute_called "podman rm"
    refute_called "podman rmi"
    refute_called "volume rm"
    refute_called "systemctl --user stop"
    refute_called "daemon-reload"
}

@test "start fresh refuses an option it doesn't know" {
    podman_host
    run run_script start-fresh.sh --nonsense
    assert_failure 2
}
