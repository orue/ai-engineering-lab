#!/usr/bin/env bash
# probe-journal.sh — Run on the server, once per runtime: can a container read
# the logs and name the containers without the runtime's socket?
#
# Usage: ./tests/probe-journal.sh
#
# Starts two throwaway containers (ailab-probe-*) on the active runtime and
# removes them again. Changes nothing else.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../scripts/lib-ai-engineering-lab.sh"

ALLOY_IMAGE=docker.io/grafana/alloy:v1.22.0
marker="ailab-probe-$$-$RANDOM"
config=$(mktemp)

cleanup() {
    engine rm -f ailab-probe-writer ailab-probe-reader >/dev/null 2>&1 || true
    rm -f "$config"
}
trap cleanup EXIT

require_runtime
echo "Runtime: $AI_ENGINEERING_LAB_RUNTIME ${DOCKER_MODE:-}  ($(runtime_version "$AI_ENGINEERING_LAB_RUNTIME"))"
echo "Your groups: $(id -nG)"

cat > "$config" <<'EOF'
loki.source.journal "probe" {
  max_age    = "1h"
  forward_to = [loki.echo.probe.receiver]
}
loki.echo "probe" {}
EOF
chmod 644 "$config"

# $0 is expanded by the container's shell, not here.
# shellcheck disable=SC2016
engine run -d --name ailab-probe-writer --log-driver journald "$HELPER_IMAGE" \
    sh -c 'while true; do echo "$0-ok"; sleep 2; done' "$marker" >/dev/null

# probe_logs <label> [extra run options]...
probe_logs() {
    local label="$1" out
    shift
    engine rm -f ailab-probe-reader >/dev/null 2>&1 || true
    local -a mounts=(-v "$config:/probe.alloy:ro" -v /etc/machine-id:/etc/machine-id:ro)
    local dir
    for dir in /var/log/journal /run/log/journal; do
        [ ! -d "$dir" ] || mounts+=(-v "$dir:$dir:ro")
    done
    if ! out=$(engine run -d --name ailab-probe-reader "$@" "${mounts[@]}" "$ALLOY_IMAGE" \
        run --stability.level=experimental --storage.path=/tmp/alloy /probe.alloy 2>&1); then
        echo "Logs, $label: couldn't start: $(tail -1 <<< "$out")"
        return 1
    fi
    sleep 20
    out=$(engine logs ailab-probe-reader 2>&1 || true)
    # Not the bare marker: sudo and others log the command line that has it.
    if grep -q "$marker-ok" <<< "$out"; then
        echo "Logs, $label: READABLE"
    else
        echo "Logs, $label: NOT readable"
        grep -iE "error|denied|permission" <<< "$out" | head -3 || true
        return 1
    fi
}

echo
probe_logs "default" || {
    # Rootless Docker can keep the user's groups (systemd-journal, adm).
    is_docker || probe_logs "with --group-add keep-groups" --group-add keep-groups || true
}

echo
echo "Cgroup paths (can metrics be matched to a container name?):"
for name in ailab-probe-writer $(engine ps --format '{{.Names}}' | grep '^ailab-' | grep -v '^ailab-probe-' | head -3); do
    pid=$(engine inspect -f '{{.State.Pid}}' "$name")
    echo "  $name: $(cut -d: -f3 "/proc/$pid/cgroup" 2>/dev/null | head -1)"
done
