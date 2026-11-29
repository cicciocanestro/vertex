#!/usr/bin/env bash
# Runs the complete suite repeatedly to catch flakiness that a single green run
# hides. Logs stay outside the repository (.build/stress).
#
# Usage: Scripts/stress-tests.sh [runs]   (default: 20)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

RUNS="${1:-20}"
LOG_DIR="${VERTEX_STRESS_DIR:-$ROOT/.build/stress}"
mkdir -p "$LOG_DIR"

# Build once, then run the same binary: rebuilding for every iteration would
# measure the compiler, not the tests.
swift build -c debug
BIN="$(swift build -c debug --show-bin-path)/VertexTestRunner"

TEST_ISO_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vertex-stress.XXXXXX")"
cleanup() {
    rm -rf "$TEST_ISO_DIR"
}
trap cleanup EXIT INT TERM

for run in $(seq 1 "$RUNS"); do
    echo "→ Run $run/$RUNS"
    RUN_DIR="$TEST_ISO_DIR/run-$run"
    RUN_SUITE="app.vertex.torrent.stress.$$.$run"
    mkdir -p "$RUN_DIR/data" "$RUN_DIR/downloads"
    if ! VERTEX_TEST_REPORT="$LOG_DIR/run-$run.xml" \
        VERTEX_DATA_DIR="$RUN_DIR/data" \
        VERTEX_DOWNLOADS_DIR="$RUN_DIR/downloads" \
        VERTEX_DEFAULTS_SUITE="$RUN_SUITE" \
        VERTEX_NOTIFICATIONS_DISABLED=1 \
        VERTEX_KEYCHAIN_DISABLED=1 \
        "$BIN" >"$LOG_DIR/run-$run.log" 2>&1; then
        defaults delete "$RUN_SUITE" >/dev/null 2>&1 || true
        rm -rf "$RUN_DIR"
        echo "✗ Run $run fallita: $LOG_DIR/run-$run.log" >&2
        tail -20 "$LOG_DIR/run-$run.log" >&2
        exit 1
    fi
    defaults delete "$RUN_SUITE" >/dev/null 2>&1 || true
    rm -rf "$RUN_DIR"
    grep -E "Superati:|Falliti:" "$LOG_DIR/run-$run.log" | tail -2 || true
done

echo "✓ $RUNS run consecutive verdi (log in $LOG_DIR)"
