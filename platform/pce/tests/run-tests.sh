#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
IN="$REPO_ROOT/platform/pce/bridge/tmp/forth_in.txt"

cat "$SCRIPT_DIR/tester-pce.fs" \
    "$REPO_ROOT/tests/core_a.fs" \
    "$REPO_ROOT/tests/core_b.fs" \
    "$REPO_ROOT/tests/core_c.fs" \
    >> "$IN"

