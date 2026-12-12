#!/usr/bin/env bash
set -euo pipefail

# Verify that a Vertex.app bundle is self-contained and honest about its
# minimum macOS version.
#
# Usage:
#   Scripts/verify-bundle.sh [APP] [EXPECTED_MIN] [EXPECTED_ARCH]
#
# Examples:
#   Scripts/verify-bundle.sh dist/Vertex.app 15.0 arm64
#   Scripts/verify-bundle.sh dist/Vertex.app
#
# It fails if:
#   - the executable or a bundled dylib requires a newer macOS than Info.plist;
#   - there are dependencies outside the bundle/System (for example Homebrew);
#   - a bundled @executable_path/@loader_path dependency is missing;
#   - there are non-system LC_RPATH entries;
#   - the architectures are inconsistent;
#   - the bundle or any Mach-O fails strict signature verification.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=Scripts/app.env
source "$SCRIPT_DIR/app.env"
# shellcheck source=Scripts/lib/macho.sh
source "$SCRIPT_DIR/lib/macho.sh"

resolve_physical() {
    if command -v realpath >/dev/null 2>&1; then
        realpath "$1" 2>/dev/null && return 0
    fi
    if command -v perl >/dev/null 2>&1; then
        local resolved
        resolved="$(perl -MCwd -e 'print Cwd::abs_path($ARGV[0])' "$1" 2>/dev/null)" && [ -n "$resolved" ] && printf '%s\n' "$resolved" && return 0
    fi
    # Last resort: parent physical + basename (does not resolve a final
    # symlink component — only reached where neither tool exists).
    local dir
    dir="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)" || return 1
    printf '%s/%s\n' "$dir" "$(basename "$1")"
}

APP="${1:-dist/${VERTEX_APP_NAME}.app}"
EXPECTED_MIN="${2:-$VERTEX_MIN_MACOS}"
EXPECTED_ARCH="${3:-$VERTEX_ARCH}"
INFO="$APP/Contents/Info.plist"
BIN="$APP/Contents/MacOS/${VERTEX_APP_NAME}"

if [ ! -d "$APP" ]; then
    echo "✗ Bundle non trovato: $APP" >&2
    exit 1
fi
APP_REAL="$(resolve_physical "$APP")"
if [ ! -f "$INFO" ] || [ ! -f "$BIN" ]; then
    echo "✗ Bundle incompleto: $APP" >&2
    exit 1
fi

DECLARED_MIN="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$INFO")"
if [ -z "$DECLARED_MIN" ]; then
    echo "✗ LSMinimumSystemVersion mancante in $INFO" >&2
    exit 1
fi

DECLARED_EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO")"
if [ "$DECLARED_EXEC" != "$VERTEX_APP_NAME" ]; then
    echo "✗ Info.plist dichiara l'eseguibile '$DECLARED_EXEC', atteso '$VERTEX_APP_NAME'" >&2
    exit 1
fi

if [ -n "$EXPECTED_MIN" ] && [ "$DECLARED_MIN" != "$EXPECTED_MIN" ]; then
    echo "✗ Info.plist dichiara macOS $DECLARED_MIN, atteso $EXPECTED_MIN" >&2
    exit 1
fi

MACHOS=()
while IFS= read -r -d '' file; do
    # -L follows symlinks, so a symlinked Mach-O cannot escape the checks
    # below. Capture first: pipefail + `grep -q` can race on SIGPIPE.
    file_type="$(file -bL "$file" 2>/dev/null || true)"
    if grep -q 'Mach-O' <<<"$file_type"; then
        MACHOS+=("$file")
    fi
done < <(find "$APP/Contents" \( -type f -o -type l \) -print0)

if [ "${#MACHOS[@]}" -eq 0 ]; then
    echo "✗ Nessun file Mach-O trovato in $APP" >&2
    exit 1
fi

MAX_MINOS="0.0"
BUNDLE_ARCHS=""

for file in "${MACHOS[@]}"; do
    rel="${file#"$APP"/}"

    # A collected Mach-O symlink must also resolve inside the bundle: the
    # dependency containment below only covers declared dependencies.
    resolved_macho="$(resolve_physical "$file")" || resolved_macho="$file"
    case "$resolved_macho" in
        "$APP_REAL"/*)
            ;;
        *)
            echo "✗ Mach-O fuori dal bundle: $rel -> $resolved_macho" >&2
            exit 1
            ;;
    esac

    minos="$(macho_minos "$file")"
    if [ -z "$minos" ]; then
        echo "✗ Minimum OS non rilevabile: $rel" >&2
        exit 1
    fi
    if version_gt "$minos" "$MAX_MINOS"; then
        MAX_MINOS="$minos"
    fi

    archs="$(lipo -archs "$file" 2>/dev/null || true)"
    if [ -z "$archs" ]; then
        echo "✗ Architettura non rilevabile: $rel" >&2
        exit 1
    fi
    if [ -z "$BUNDLE_ARCHS" ]; then
        BUNDLE_ARCHS="$archs"
    elif [ "$archs" != "$BUNDLE_ARCHS" ]; then
        echo "✗ Architetture incoerenti: $rel ha '$archs', il bundle ha '$BUNDLE_ARCHS'" >&2
        exit 1
    fi

    while IFS= read -r dependency; do
        [ -n "$dependency" ] || continue
        dependency_path=""
        case "$dependency" in
            @executable_path/*)
                dependency_path="${dependency/@executable_path/$(dirname "$BIN")}"
                ;;
            @loader_path/*)
                dependency_path="${dependency/@loader_path/$(dirname "$file")}"
                ;;
            /usr/lib/*|/System/Library/*|/Library/Apple/*)
                ;;
            *)
                echo "✗ Dipendenza esterna in $rel: $dependency" >&2
                exit 1
                ;;
        esac
        if [ -n "$dependency_path" ]; then
            if [ ! -f "$dependency_path" ]; then
                echo "✗ Dipendenza inclusa mancante in $rel: $dependency" >&2
                exit 1
            fi
            # Existence alone is not enough: an @loader_path/../.. escape
            # (or a symlink component) must not smuggle a library from
            # outside the bundle past verification.
            resolved_dependency="$(resolve_physical "$dependency_path")" || resolved_dependency="$dependency_path"
            case "$resolved_dependency" in
                "$APP_REAL"/*)
                    ;;
                *)
                    echo "✗ Dipendenza inclusa fuori dal bundle in $rel: $dependency" >&2
                    exit 1
                    ;;
            esac
        fi
    done < <(macho_dependencies "$file")

    while IFS= read -r rpath; do
        [ -n "$rpath" ] || continue
        case "$rpath" in
            /usr/lib/swift)
                continue
                ;;
        esac
        echo "✗ LC_RPATH non ammesso in $rel: $rpath" >&2
        exit 1
    done < <(macho_rpaths "$file")
done

if version_gt "$MAX_MINOS" "$DECLARED_MIN"; then
    echo "✗ Il bundle richiede macOS $MAX_MINOS ma Info.plist dichiara $DECLARED_MIN" >&2
    exit 1
fi

if [ -n "$EXPECTED_ARCH" ] && [ "$BUNDLE_ARCHS" != "$EXPECTED_ARCH" ]; then
    echo "✗ Architettura del bundle '$BUNDLE_ARCHS', attesa '$EXPECTED_ARCH'" >&2
    exit 1
fi

# `--deep` is deprecated and only validates what it happens to find: verify
# every Mach-O explicitly, with the same strict check, so a partially signed
# dylib cannot hide inside the bundle.
for file in "${MACHOS[@]}"; do
    if ! codesign --verify --strict "$file" 2>/dev/null; then
        echo "✗ Firma non valida: ${file#"$APP"/}" >&2
        exit 1
    fi
done
if ! codesign --verify --strict "$APP"; then
    echo "✗ Firma non valida per $APP" >&2
    exit 1
fi

echo "✓ Bundle verificato: $APP"
echo "  macOS minimo dichiarato: $DECLARED_MIN"
echo "  macOS minimo dei binari: $MAX_MINOS"
echo "  Architettura:            $BUNDLE_ARCHS"
