#!/usr/bin/env bash
# Deprecated: the menu moved to ./ai-engineering-lab.sh in the project root.
# This shim keeps old instructions working and will be removed in a future
# release.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
echo "Note: scripts/install.sh is deprecated and will be removed in a future release." >&2
echo "      Use ./ai-engineering-lab.sh from the project root instead." >&2
echo >&2
exec "$PROJECT_DIR/ai-engineering-lab.sh" "$@"
