#!/usr/bin/env bash
set -euo pipefail

# Removes the temporary signing keychain created by import-signing-cert.sh.
# Always runs as a final CI step (`if: always()`).

if [ -z "${VERTEX_SIGNING_KEYCHAIN:-}" ]; then
    exit 0
fi

if command -v security >/dev/null 2>&1; then
    REMAINING=()
    while IFS= read -r kc_line; do
        kc_clean="$(printf '%s' "$kc_line" | sed 's/^ *//; s/"//g')"
        if [ -n "$kc_clean" ] && [ "$kc_clean" != "$VERTEX_SIGNING_KEYCHAIN" ]; then
            REMAINING+=("$kc_clean")
        fi
    done < <(security list-keychains -d user 2>/dev/null || true)
    if [ "${#REMAINING[@]}" -gt 0 ]; then
        security list-keychains -d user -s "${REMAINING[@]}" >/dev/null 2>&1 || true
    fi
    security delete-keychain "$VERTEX_SIGNING_KEYCHAIN" >/dev/null 2>&1 || true
fi
if [ -n "${VERTEX_SIGNING_WORK:-}" ] && [ -d "$VERTEX_SIGNING_WORK" ]; then
    # Only ever delete the mktemp directory import-signing-cert.sh made:
    # VERTEX_SIGNING_WORK is env-derived, and rm -rf must not follow it to
    # an arbitrary location.
    case "$VERTEX_SIGNING_WORK" in
        "${RUNNER_TEMP:-/nonexistent}/vertex-signing."* \
        |"${TMPDIR:-/nonexistent}/vertex-signing."* \
        |/tmp/vertex-signing.* \
        |/private/tmp/vertex-signing.* \
        |/var/folders/*/vertex-signing.*)
            rm -rf "$VERTEX_SIGNING_WORK"
            ;;
        *)
            echo "✗ VERTEX_SIGNING_WORK fuori dall'area temporanea attesa, rimozione rifiutata: $VERTEX_SIGNING_WORK" >&2
            ;;
    esac
fi
echo "· Keychain di firma temporaneo rimosso."
