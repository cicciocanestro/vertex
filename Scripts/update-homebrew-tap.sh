#!/usr/bin/env bash
set -euo pipefail

# Updates the official Homebrew Tap (cicciocanestro/homebrew-tap) with the
# version and SHA-256 of a published Vertex GitHub Release.
#
# Usage:
#   ./Scripts/update-homebrew-tap.sh [v1.14.0]
#
# When no tag is passed, reads CFBundleShortVersionString from Resources/Info.plist.
# Can be run locally after a release (uses `gh` credentials) or from CI when
# HOMEBREW_TAP_TOKEN is configured.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# shellcheck source=Scripts/app.env
source "$ROOT/Scripts/app.env"

TAG="${1:-}"
if [ -z "$TAG" ]; then
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
    TAG="v${VERSION}"
else
    VERSION="${TAG#v}"
    TAG="v${VERSION}"
fi

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "✗ Versione non valida: ${VERSION}" >&2
    exit 1
fi

TAP_REPO="${VERTEX_TAP_REPO:-cicciocanestro/homebrew-tap}"
DMG_NAME="${VERTEX_APP_NAME}-${VERSION}-macOS${VERTEX_MIN_MACOS}-${VERTEX_ARCH}.dmg"
SHA_FILE="${DMG_NAME}.sha256"

TMP_DIR="$(mktemp -d /tmp/vertex-tap-update.XXXXXX)"
CLEANED_UP=0
cleanup() {
    if [ "$CLEANED_UP" -eq 1 ]; then
        return 0
    fi
    CLEANED_UP=1
    rm -rf "${TMP_DIR:?}"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

# Cooldown: the hourly tap workflow alone is not the only entry point (this
# script also runs from the release job), so the delay lives here where every
# promoted update passes through it. VERTEX_TAP_SKIP_COOLDOWN=1 is the manual
# urgent-patch escape hatch; it never bypasses the attestation check below.
COOLDOWN_SECONDS="${VERTEX_TAP_COOLDOWN_SECONDS:-86400}"
if [ "${VERTEX_TAP_SKIP_COOLDOWN:-0}" != "1" ] && [[ "$COOLDOWN_SECONDS" =~ ^[0-9]+$ ]] && [ "$COOLDOWN_SECONDS" -gt 0 ]; then
    PUBLISHED_AT="$(gh api "repos/cicciocanestro/vertex/releases/tags/${TAG}" --jq .published_at)"
    if [ -n "$PUBLISHED_AT" ] && [ "$PUBLISHED_AT" != "null" ]; then
        PUBLISHED_EPOCH="$(date -j -f "%Y-%m-%dT%H:%M:%SZ" "$PUBLISHED_AT" +%s 2>/dev/null || date -d "$PUBLISHED_AT" +%s)"
        NOW_EPOCH="$(date +%s)"
        AGE_SECONDS=$((NOW_EPOCH - PUBLISHED_EPOCH))
        if [ "$AGE_SECONDS" -lt "$COOLDOWN_SECONDS" ]; then
            echo "· Release ${TAG} di ${AGE_SECONDS}s (< cooldown ${COOLDOWN_SECONDS}s): aggiornamento tap rimandato."
            exit 0
        fi
    fi
fi

echo "→ Recupero checksum canonico per ${TAG} (${DMG_NAME})…"
if [ "${GITHUB_ACTIONS:-}" = "true" ] && [ -f "dist/${SHA_FILE}" ]; then
    SHA256="$(awk '{print $1}' "dist/${SHA_FILE}")"
    DMG_LOCAL="dist/${DMG_NAME}"
else
    gh release download "$TAG" --repo "cicciocanestro/vertex" --pattern "$SHA_FILE" --pattern "$DMG_NAME" --dir "$TMP_DIR"
    SHA256="$(awk '{print $1}' "$TMP_DIR/$SHA_FILE")"
    DMG_LOCAL="$TMP_DIR/$DMG_NAME"
fi

# The .sha256 above shares a channel with the DMG, so it only detects
# corruption. Require build provenance from the canonical CI workflow and
# this exact tag before promoting either checksum or DMG to the tap.
if [ ! -f "$DMG_LOCAL" ]; then
    echo "✗ DMG non disponibile per la verifica di attestazione: $DMG_LOCAL" >&2
    exit 1
fi
echo "→ Verifica attestazione di provenienza per ${DMG_NAME}…"
gh attestation verify "$DMG_LOCAL" --repo cicciocanestro/vertex \
    --signer-workflow cicciocanestro/vertex/.github/workflows/ci.yml \
    --source-ref "refs/tags/${TAG}"

if [[ ! "$SHA256" =~ ^[0-9a-f]{64}$ ]]; then
    echo "✗ SHA-256 non valido: ${SHA256:-vuoto}" >&2
    exit 1
fi

echo "  Versione: ${VERSION}"
echo "  SHA-256:  ${SHA256}"

TAP_CLONE="$TMP_DIR/homebrew-tap"
GIT_AUTH_ENV=()
if [ -n "${HOMEBREW_TAP_TOKEN:-}" ]; then
    AUTH_B64="$(printf 'x-access-token:%s' "$HOMEBREW_TAP_TOKEN" | base64 | tr -d '\n')"
    GIT_AUTH_ENV=(
        GIT_CONFIG_COUNT=1
        "GIT_CONFIG_KEY_0=http.https://github.com/.extraheader"
        "GIT_CONFIG_VALUE_0=AUTHORIZATION: basic ${AUTH_B64}"
    )
    env "${GIT_AUTH_ENV[@]}" git clone "https://github.com/${TAP_REPO}.git" "$TAP_CLONE"
else
    gh repo clone "$TAP_REPO" "$TAP_CLONE"
fi

if [ -n "${VERTEX_HOMEBREW_MACOS:-}" ]; then
    MACOS_SYMBOL="${VERTEX_HOMEBREW_MACOS#:}"
else
    case "$VERTEX_MIN_MACOS" in
        13|13.*) MACOS_SYMBOL="ventura" ;;
        14|14.*) MACOS_SYMBOL="sonoma" ;;
        15|15.*) MACOS_SYMBOL="sequoia" ;;
        16|16.*|26|26.*) MACOS_SYMBOL="tahoe" ;;
        *)
            echo "⚠ VERTEX_MIN_MACOS='${VERTEX_MIN_MACOS}' non mappato: fallback esplicito su :sequoia (imposta VERTEX_HOMEBREW_MACOS per sovrascrivere)" >&2
            MACOS_SYMBOL="sequoia"
            ;;
    esac
fi

# The symbol is interpolated into the Ruby cask below: whitelist it so an
# env-provided value cannot inject Ruby syntax through the heredoc.
case "$MACOS_SYMBOL" in
    ventura|sonoma|sequoia|tahoe)
        ;;
    *)
        echo "✗ Simbolo macOS non valido per il Cask: '$MACOS_SYMBOL' (atteso: ventura, sonoma, sequoia, tahoe)" >&2
        exit 1
        ;;
esac

mkdir -p "$TAP_CLONE/Casks"
cat > "$TAP_CLONE/Casks/vertex.rb" <<RUBY
cask "vertex" do
  version "${VERSION}"
  sha256 "${SHA256}"

  url "https://github.com/cicciocanestro/vertex/releases/download/v#{version}/Vertex-#{version}-macOS${VERTEX_MIN_MACOS}-${VERTEX_ARCH}.dmg"
  name "Vertex"
  desc "Native BitTorrent client built with SwiftUI and libtorrent"
  homepage "https://github.com/cicciocanestro/vertex"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :${VERTEX_ARCH}
  depends_on macos: :${MACOS_SYMBOL}

  app "Vertex.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args: ["-dr", "com.apple.quarantine", "{{appdir}}/Vertex.app"]
  end

  zap trash: [
    "~/Library/Application Support/Vertex",
    "~/Library/Preferences/app.vertex.torrent.plist",
    "~/Library/Saved Application State/app.vertex.torrent.savedState",
  ]
end
RUBY

if git -C "$TAP_CLONE" diff --quiet -- Casks/vertex.rb; then
    echo "✓ ${TAP_REPO} è già aggiornato a Vertex ${VERSION}."
    exit 0
fi

git -C "$TAP_CLONE" add Casks/vertex.rb
git -C "$TAP_CLONE" commit -m "vertex ${VERSION}"
if [ "${#GIT_AUTH_ENV[@]}" -gt 0 ]; then
    env "${GIT_AUTH_ENV[@]}" git -C "$TAP_CLONE" pull --rebase origin main
    env "${GIT_AUTH_ENV[@]}" git -C "$TAP_CLONE" push origin main
else
    git -C "$TAP_CLONE" pull --rebase origin main
    git -C "$TAP_CLONE" push origin main
fi

echo "✓ Tap Homebrew aggiornato: ${TAP_REPO} (vertex ${VERSION})"
