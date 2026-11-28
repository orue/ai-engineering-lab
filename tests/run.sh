#!/usr/bin/env bash
# tests/run.sh — Run the unit tests.
#
# Usage: ./tests/run.sh [--docker|--local] [bats options] [files or dirs]
#   (no file or dir)   Run everything under tests/unit
#   --docker           Run in the test container even where bats could run here
#   --local            Run with this machine's bats
# Env: TEST_IMAGE       Use this image instead of building tests/Dockerfile
#
# The scripts need bash 5 and GNU tools. On Linux with bats installed the tests
# run directly; anywhere else (e.g. macOS) they run in an Ubuntu 24.04
# container with no network and the repo mounted read-only. The first container
# run builds the image, which downloads the base image and bats.
#
# Examples:
#   ./tests/run.sh tests/unit/config.bats
#   ./tests/run.sh --filter 'set_state'

# This file must also work with macOS's bash 3.2.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

mode=auto
case "${1:-}" in
    --docker) mode=docker; shift ;;
    --local)  mode=local; shift ;;
    -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

cd "$ROOT"

if [ -z "$(find tests -name '*.bats' 2>/dev/null)" ]; then
    echo "No tests yet: nothing matches tests/**/*.bats."
    exit 0
fi

# Add the default directory unless a file or directory was named.
named=false
for arg in "$@"; do
    if [ -e "$arg" ]; then named=true; fi
done
if [ "$named" = false ]; then set -- "$@" tests/unit; fi

if [ "$mode" = auto ]; then
    mode=docker
    # shellcheck disable=SC2016  # expanded by the bash being checked
    if [ "$(uname -s)" = Linux ] && command -v bats >/dev/null 2>&1 \
        && bash -c '[ "${BASH_VERSINFO[0]}" -ge 5 ]'; then
        mode=local
    fi
fi

if [ "$mode" = local ]; then
    if ! command -v bats >/dev/null 2>&1; then
        echo "bats isn't installed. Install it (sudo apt-get install bats) or use --docker." >&2
        exit 1
    fi
    exec bats --recursive "$@"
fi

if ! docker info >/dev/null 2>&1; then
    echo "The tests need Docker here, and it isn't installed or running." >&2
    exit 1
fi
image="${TEST_IMAGE:-}"
if [ -z "$image" ]; then
    image="ai-engineering-lab-tests"
    # Cached after the first run, so this is quick.
    docker build --quiet --tag "$image" --file tests/Dockerfile tests >/dev/null
fi
exec docker run --rm --network none --volume "$ROOT:/repo:ro" --workdir /repo \
    "$image" bats --recursive "$@"
