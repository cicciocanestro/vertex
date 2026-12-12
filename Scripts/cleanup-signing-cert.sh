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
    # an arbitrary location. Canonicalize first (pwd -P resolves symlinks
    # and ..), then require a direct child named vertex-signing.* of one
    # of the expected temporary roots, itself canonicalized.
    work_phys="$(cd "$VERTEX_SIGNING_WORK" 2>/dev/null && pwd -P)" || work_phys=""
    allowed=0
    for base in "${RUNNER_TEMP:-}" "${TMPDIR:-}" "/tmp" "/private/tmp"; do
        [ -n "$base" ] && [ -d "$base" ] || continue
        base_phys="$(cd "$base" 2>/dev/null && pwd -P)" || continue
        case "$(basename "$work_phys")" in
            vertex-signing.*)
                if [ "$(dirname "$work_phys")" = "$base_phys" ]; then
                    allowed=1
                fi
                ;;
        esac
    done
    if [ "$allowed" -eq 1 ]; then
        rm -rf "$work_phys"
    else
        echo "✗ VERTEX_SIGNING_WORK fuori dall'area temporanea attesa, rimozione rifiutata: $VERTEX_SIGNING_WORK" >&2
    fi
fi
echo "· Keychain di firma temporaneo rimosso."
