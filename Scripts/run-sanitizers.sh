#!/usr/bin/env bash
# Runs the automated suite under a sanitizer.
#
# Usage: Scripts/run-sanitizers.sh thread|address
#
# The pinned engine dependencies are deliberately not instrumented: the point is
# to check our Swift code and the C++ bridge we own, not to rebuild libtorrent.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="${1:-thread}"
case "$MODE" in
    thread|address) ;;
    *)
        echo "uso: $0 thread|address" >&2
        exit 2
        ;;
esac

"$ROOT/Scripts/build-deps.sh"

echo "→ Compilazione con sanitizer: $MODE"
swift build -c debug --sanitize="$MODE"

BIN="$(swift build -c debug --sanitize="$MODE" --show-bin-path)/VertexTestRunner"
if [[ ! -x "$BIN" ]]; then
    echo "✗ Test runner non trovato: $BIN" >&2
    exit 1
fi

echo "→ Esecuzione suite con sanitizer: $MODE"
TEST_ISO_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vertex-sanitizers.XXXXXX")"
TEST_DEFAULTS_SUITE="${VERTEX_DEFAULTS_SUITE:-app.vertex.torrent.sanitizers.$$}"
OWN_DEFAULTS_SUITE=0
if [[ -z "${VERTEX_DEFAULTS_SUITE:-}" ]]; then
    OWN_DEFAULTS_SUITE=1
fi
CLEANED_UP=0
cleanup() {
    if [[ "$CLEANED_UP" -eq 1 ]]; then
        return 0
    fi
    CLEANED_UP=1
    if [[ "$OWN_DEFAULTS_SUITE" -eq 1 ]]; then
        defaults delete "$TEST_DEFAULTS_SUITE" >/dev/null 2>&1 || true
    fi
    rm -rf "$TEST_ISO_DIR"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

export VERTEX_SANITIZER="$MODE"
export VERTEX_DATA_DIR="${VERTEX_DATA_DIR:-$TEST_ISO_DIR/data}"
export VERTEX_DOWNLOADS_DIR="${VERTEX_DOWNLOADS_DIR:-$TEST_ISO_DIR/downloads}"
export VERTEX_DEFAULTS_SUITE="$TEST_DEFAULTS_SUITE"
export VERTEX_NOTIFICATIONS_DISABLED=1
export VERTEX_KEYCHAIN_DISABLED=1
if [[ "$MODE" == "thread" ]]; then
    TSAN_OPTIONS="${TSAN_OPTIONS:-halt_on_error=1}" "$BIN"
else
    ASAN_OPTIONS="${ASAN_OPTIONS:-halt_on_error=1}" "$BIN"
fi
