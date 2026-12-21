# shellcheck shell=bash
# $status and $output are set by bats' `run`.
# shellcheck disable=SC2154
# tests/helpers.bash — shared setup for the unit tests. In a test file:
#
#   load ../helpers
#   setup() { sandbox_setup; }
#
# sandbox_setup gives each test an empty HOME and a PATH holding only basic
# tools, so no test can reach a real docker, systemctl, sudo or
# network. A test adds the commands it needs as stubs.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

# The only real commands a test can run. Never add one that changes the host or
# talks to a container runtime, a package manager or the network: stub those.
_SAFE_TOOLS=(
    awk basename bash cat chmod cmp comm cp cut date diff dirname du env find flock grep
    gzip head id install ln ls md5sum mkdir mktemp mv od paste perl readlink rm
    rmdir sed seq sh sleep sort stat tail tar tee timeout touch tr uname uniq wc
    xargs
)

sandbox_setup() {
    unset "${!AI_ENGINEERING_LAB_@}" "${!_AI_ENGINEERING_LAB_@}" "${!XDG_@}"
    unset DOCKER_HOST DOCKER_CONTEXT DOCKER_MODE COMPOSE_DEPLOY_DIR BACKUP_DEST MAX_BACKUPS TIMESTAMP
    unset BACKUP_STACKS BACKUP_STATE BACKUP_PG_DUMP BACKUP_DAYS BACKUP_TIMES BACKUP_REMOTE

    export HOME="$BATS_TEST_TMPDIR/home"
    export USER=tester
    export NO_COLOR=1 AI_ENGINEERING_LAB_NO_GUM=1
    # What the scripts set before calling library functions that need them.
    export PROJECT_DIR="$REPO_ROOT"

    export STUB_BIN="$BATS_TEST_TMPDIR/stubs"
    export STUB_LOG="$BATS_TEST_TMPDIR/calls.log"
    mkdir -p "$HOME" "$STUB_BIN"
    : > "$STUB_LOG"

    local safe="$BATS_RUN_TMPDIR/safe-bin" tool path
    if [ ! -d "$safe" ]; then
        mkdir -p "$safe"
        for tool in "${_SAFE_TOOLS[@]}"; do
            path=$(type -P "$tool") && ln -sf "$path" "$safe/$tool"
        done
    fi
    export PATH="$STUB_BIN:$safe"
}

# no_stack_files — load no scripts/stacks/*.sh, so STACK_ORDER and the catalog
# hold only the built-in stacks. For tests that list every stack by name.
no_stack_files() {
    export AI_ENGINEERING_LAB_STACKS_DIR="$BATS_TEST_TMPDIR/no-stacks"
    mkdir -p "$AI_ENGINEERING_LAB_STACKS_DIR"
}

# fixture_stack_files — load the stack files in tests/fixtures/stacks/ (the
# eleven planned stacks as they were when stack files were introduced) instead
# of scripts/stacks/, so a stack becoming available doesn't change what a test
# that names every stack expects.
fixture_stack_files() {
    export AI_ENGINEERING_LAB_STACKS_DIR="$REPO_ROOT/tests/fixtures/stacks"
}

# catalog_missing_fields — "<array>[<stack>] is missing" for each catalog field a
# catalog stack lacks; prints nothing when every stack has every field.
catalog_missing_fields() {
    # shellcheck disable=SC2016  # expanded by the shell lib starts
    lib '
        for s in $(catalog_stacks); do
            for a in STACK_RAM_MB STACK_PHASE STACK_ROLE STACK_SKILLS \
                     STACK_CLOUD_EQUIV STACK_DOCS_URL STACK_SUMMARY; do
                declare -n ref=$a
                [ -n "${ref[$s]:-}" ] || echo "$a[$s] is missing"
                unset -n ref
            done
        done'
}

# ── Stubs ─────────────────────────────────────────────────────

# stub <name> [body] — put a fake command on PATH. Each call is logged to
# $STUB_LOG as "<name> <args>". The body is bash that sees the call's
# arguments as "$@"; without one the stub succeeds silently.
stub() {
    local name="$1" body="${2:-exit 0}"
    {
        echo '#!/usr/bin/env bash'
        # shellcheck disable=SC2016  # expanded when the stub runs
        printf 'printf "%%s\\n" "%s $*" >> "$STUB_LOG"\n' "$name"
        printf '%s\n' "$body"
    } > "$STUB_BIN/$name"
    chmod +x "$STUB_BIN/$name"
}

unstub() { rm -f "$STUB_BIN/$1"; }

# fake_runtime docker [version] [body] — an installed Docker: answers
# --version the way the real CLI does, and runs the body for anything else.
# `docker version` is answered as a real Docker engine (Engine, containerd,
# runc and docker-init as server components) unless the body mentions
# "version", which means it answers that itself. STUB_PODMAN=1,
# STUB_VERSION_FAILS=1 and STUB_VERSION_EMPTY=1 change that answer (see
# tests/fixtures/engine-version.sh).
fake_runtime() {
    local rt="$1" ver="${2:-}" body="${3:-exit 0}" line own=""
    case "$rt" in
        docker) line="Docker version ${ver:-29.1.2}, build abc1234" ;;
        *) echo "fake_runtime: unknown runtime $rt" >&2; return 1 ;;
    esac
    if [[ "$body" != *version* ]]; then
        # shellcheck disable=SC2016  # expanded when the stub runs
        own='if [ "${1:-}" = version ]; then
    source "$REPO_ROOT/tests/fixtures/engine-version.sh"
    shift
    engine_version_answer "$@"
    exit
fi
'
    fi
    stub "$rt" "if [ \"\${1:-}\" = --version ]; then echo '$line'; exit 0; fi
$own$body"
}

# fake_socket <path> — a unix socket, for code that tests for one with -S.
fake_socket() {
    mkdir -p "$(dirname "$1")"
    perl -MIO::Socket::UNIX -e \
        'IO::Socket::UNIX->new(Local => $ARGV[0], Listen => 1) or die "$!\n"' "$1"
}

# ── Settings files ────────────────────────────────────────────

conf_file() { echo "$HOME/.config/containers/systemd/.ai-engineering-lab.conf"; }
env_file() { echo "$HOME/.config/containers/systemd/.env"; }
state_file() { echo "$HOME/.config/ai-engineering-lab/install-state"; }

# Append lines to a settings file: write_conf 'RUNTIME="docker"' 'SERVER_COUNT=1'
_append() {
    local file="$1"; shift
    mkdir -p "$(dirname "$file")"
    printf '%s\n' "$@" >> "$file"
}
write_conf() { _append "$(conf_file)" "$@"; }
write_env() { _append "$(env_file)" "$@"; }
write_state() { _append "$(state_file)" "$@"; }

# use_runtime docker [rootful|rootless] — record Docker as the runtime
# and fake it as installed. systemctl and sockets are left to the test.
use_runtime() {
    fake_runtime docker
    write_conf 'RUNTIME="docker"'
    write_conf "DOCKER_MODE=\"${2:-rootful}\""
}

# ── Deployed stacks ───────────────────────────────────────────

compose_dir() { echo "$HOME/.config/ai-engineering-lab/compose"; }

# Every stack's compose project folder.
deploy_compose() {
    local stack dir
    for stack in postgres object-storage llm jupyter dashboard; do
        dir="$(compose_dir)/$stack"
        mkdir -p "$dir"
        cp "$REPO_ROOT/compose/$stack/compose.yaml" "$dir/"
        echo compose.yaml > "$dir/.compose-files"
    done
}

# A host with every stack installed. Add a fake runtime body or a systemctl
# stub afterwards to change how they answer.
docker_host() {
    use_runtime docker
    stub systemctl
    deploy_compose
}

# docker_host with a daemon the scripts find up. Docker is rootless, with a
# socket: the rootful socket's path can't be faked.
rootless_docker_host() {
    use_runtime docker rootless
    stub systemctl
    export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/xdg"
    fake_socket "$XDG_RUNTIME_DIR/docker.sock"
    deploy_compose
    write_env 'POSTGRES_PASSWORD=secret'
}

world() { echo "$BATS_TEST_TMPDIR/world"; }

# fake_world docker — a runtime that holds what `exists`, `has_image`
# and `in_project` say it holds. Removals succeed but change nothing, so read
# them from $STUB_LOG. `touch "$(world)/no-helper"` makes `run` fail, as when
# the helper image isn't present.
fake_world() {
    mkdir -p "$(world)"/{container,network,volume,project}
    # shellcheck disable=SC2016  # the single-quoted part runs in the stub
    fake_runtime "$1" "" "w='$(world)'"'
filtered=false
for a in "$@"; do if [ "$a" = --filter ]; then filtered=true; fi; done
# The project of a --filter label=...=<project> argument.
labelled() { local a; for a in "$@"; do case "$a" in label=*) echo "${a##*=}" ;; esac; done; }
case "$1 $2" in
    "container inspect")
        [ -f "$w/container/$3" ] || exit 1
        if [ "${4:-}" = --format ]; then cat "$w/container/$3"; fi ;;
    "network inspect") [ -f "$w/network/$3" ] ;;
    "volume inspect") [ -f "$w/volume/$3" ] ;;
    "ps -a"|"network ls"|"volume ls")
        case "$1" in ps) kind=container ;; *) kind=$1 ;; esac
        if [ "$filtered" = true ]; then
            cat "$w/project/$(labelled "$@")/${kind}s" 2>/dev/null || true
        else
            ls "$w/$kind"
        fi ;;
    "images --format") cat "$w/images" 2>/dev/null || true ;;
    "run --rm") [ ! -e "$w/no-helper" ] || exit 125 ;;
esac'
}

# exists container|network|volume <name> [volumes a container mounts...]
exists() { printf '%s\n' "${@:3}" > "$(world)/$1/$2"; }
# has_image <repository:tag>... — as the runtime lists them.
has_image() { printf '%s\n' "$@" >> "$(world)/images"; }
# in_project <project> containers|networks|volumes <name>... — labelled as its.
in_project() {
    mkdir -p "$(world)/project/$1"
    printf '%s\n' "${@:3}" > "$(world)/project/$1/$2"
}

# fake_docker_socket <open|sudo> — answer the tests of rootful Docker's socket
# (/var/run/docker.sock, a path that can't be faked) by putting a `[` function
# in BASH_ENV: the socket exists, and is writable (`open`) or not (`sudo`, so
# engine runs `sudo docker`). Reaches scripts run whole; sets DOCKER_SOCK_ACCESS.
fake_docker_socket() {
    export DOCKER_SOCK_ACCESS="$1"
    cat > "$BATS_TEST_TMPDIR/socket-shim.sh" << 'SHIM'
[() {
    local -a a=()
    local i
    for ((i = 1; i <= $#; i++)); do
        if [[ ${!i} == /var/run/docker.sock && ${#a[@]} -gt 0 ]]; then
            case "${a[-1]}" in
                -S | -e | -r) a[-1]=-n; a+=(x); continue ;;
                -w)
                    if [[ ${DOCKER_SOCK_ACCESS:-} == open ]]; then a[-1]=-n; else a[-1]=-z; fi
                    a+=(x); continue ;;
            esac
        fi
        a+=("${!i}")
    done
    builtin [ "${a[@]}"
}
SHIM
    export BASH_ENV="$BATS_TEST_TMPDIR/socket-shim.sh"
}

# Every file under HOME with a checksum, to show what changed.
snapshot() { find "$HOME" -type f -exec md5sum {} + | sort -k2; }
# The paths under a directory, relative to it.
tree() { find "$1" -mindepth 1 -printf '%P\n' | sort; }

# ── Running code under test ───────────────────────────────────

# lib <snippet> [args...] — run bash code in a fresh shell that has sourced the
# library, under the strict mode the scripts use. The args are the snippet's
# "$1"... The library reads the settings files as it loads, so write them first.
#
#   run lib 'get_config_value "$1"' RUNTIME
lib() {
    local snippet="$1"; shift
    SNIPPET="$snippet" bash -c '
        set -euo pipefail
        source "$REPO_ROOT/scripts/lib-ai-engineering-lab.sh"
        eval "$SNIPPET"' lib "$@"
}

# fns <file> <function>... — print those functions' definitions from a script,
# without running the script. <file> is relative to the repo root. Prepend the
# result to a lib snippet:
#
#   defs=$(fns scripts/upgrade.sh image_base image_tag)
#   run lib "$defs"$'\n''image_tag postgres:17'
fns() {
    local file="$REPO_ROOT/$1" name line def done_
    shift
    for name in "$@"; do
        def="" done_=false
        while IFS= read -r line; do
            if [ -z "$def" ]; then
                [[ "$line" == "$name()"* ]] || continue
                def="$line"
            else
                def+=$'\n'"$line"
                # Only a closing } or ) in column 0 can end a longer function.
                [[ "$line" == "}"* || "$line" == ")"* ]] || continue
            fi
            # The definition ends at the first of those lines where it parses
            # (a heredoc may hold a } in column 0).
            if bash -n <<< "$def" 2>/dev/null; then done_=true; break; fi
        done < "$file"
        if [ "$done_" = false ]; then
            echo "fns: couldn't extract $name from $file" >&2
            return 1
        fi
        printf '%s\n' "$def"
    done
}

# run_script <name> [args...] — run scripts/<name> with no input.
#   run run_script health.sh postgres
run_script() {
    local name="$1"; shift
    bash "$REPO_ROOT/scripts/$name" "$@" < /dev/null
}

# ── JSON ──────────────────────────────────────────────────────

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

# ── Assertions (after `run`) ──────────────────────────────────

_fail() { printf '%s\n' "$@" >&2; return 1; }

assert_equal() {  # assert_equal <actual> <expected>
    [ "$1" = "$2" ] || _fail "expected: $2" "actual:   $1"
}
assert_success() {
    [ "$status" -eq 0 ] || _fail "expected success, got status $status" "output: $output"
}
assert_failure() {  # assert_failure [status]
    if [ -n "${1:-}" ]; then
        [ "$status" -eq "$1" ] || _fail "expected status $1, got $status" "output: $output"
    else
        [ "$status" -ne 0 ] || _fail "expected failure, got success" "output: $output"
    fi
}
assert_output() { assert_equal "$output" "$1"; }
assert_output_contains() {
    [[ "$output" == *"$1"* ]] || _fail "output doesn't contain: $1" "output: $output"
}
refute_output_contains() {
    [[ "$output" != *"$1"* ]] || _fail "output shouldn't contain: $1" "output: $output"
}
assert_file_contains() {  # assert_file_contains <file> <fixed string>
    grep -qF -- "$2" "$1" 2>/dev/null \
        || _fail "$1 doesn't contain: $2" "content: $(cat "$1" 2>&1)"
}
# Stub calls, matched as a fixed substring of one "<name> <args>" line.
assert_called() {
    grep -qF -- "$1" "$STUB_LOG" || _fail "never called: $1" "calls:" "$(cat "$STUB_LOG")"
}
refute_called() {
    ! grep -qF -- "$1" "$STUB_LOG" || _fail "shouldn't have called: $1" "calls:" "$(cat "$STUB_LOG")"
}
