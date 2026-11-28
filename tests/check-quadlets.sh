#!/usr/bin/env bash
# tests/check-quadlets.sh — Check quadlet files with Podman's own generator,
# the one that turns them into systemd units on a server.
#
# Usage: ./tests/check-quadlets.sh [dir...]
#   (no dir)   Every stack's directory under quadlets/
# Env: QUADLET   The generator (default /usr/libexec/podman/quadlet)
#
# Needs Linux with Podman installed. It changes nothing: the files are copied
# into one temporary directory, as they sit together on a server, and only a
# dry run is made. It fails when the generator reports an error or leaves out a
# file's service. It doesn't show that a stack starts.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
QUADLET="${QUADLET:-/usr/libexec/podman/quadlet}"

if [ ! -x "$QUADLET" ]; then
    echo "Podman's quadlet generator isn't at $QUADLET. Run this where Podman is installed." >&2
    exit 1
fi
if [ $# -eq 0 ]; then set -- "$ROOT"/quadlets/*; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/units"

expected=()   # the service each file must turn into
for dir in "$@"; do
    for file in "$dir"/*.container "$dir"/*.volume "$dir"/*.network; do
        [ -f "$file" ] || continue
        name=$(basename "$file")
        cp "$file" "$work/units/$name"
        case "$name" in
            *.container) expected+=("${name%.container}.service") ;;
            *.volume)    expected+=("${name%.volume}-volume.service") ;;
            *.network)   expected+=("${name%.network}-network.service") ;;
        esac
    done
done
if [ ${#expected[@]} -eq 0 ]; then
    echo "No quadlet files in: $*" >&2
    exit 1
fi

# The generator's messages go to stderr, so they show as they are.
status=0
QUADLET_UNIT_DIRS="$work/units" "$QUADLET" --dryrun --user > "$work/units.out" || status=$?

failed=false
if [ "$status" -ne 0 ]; then
    echo "The generator reported errors (exit $status)." >&2
    failed=true
fi
for unit in "${expected[@]}"; do
    if ! grep -qxF -- "---$unit---" "$work/units.out"; then
        echo "No $unit was generated." >&2
        failed=true
    fi
done
if [ "$failed" = true ]; then exit 1; fi

echo "Quadlet files OK: ${#expected[@]} services generated."
