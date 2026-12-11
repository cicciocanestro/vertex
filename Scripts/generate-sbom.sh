#!/usr/bin/env bash
# Emits a CycloneDX 1.5 SBOM for the pinned engine dependencies.
#
# The versions and hashes come from Scripts/deps.env, the same file build-deps.sh
# verifies downloads against, so the SBOM cannot drift from the artifact.
#
# Usage: Scripts/generate-sbom.sh [output]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# shellcheck source=Scripts/deps.env
source Scripts/deps.env
# shellcheck source=Scripts/geoip.env
source Scripts/geoip.env

VERSION="$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)"
BUILD="$(plutil -extract CFBundleVersion raw -o - Resources/Info.plist)"
COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
OUT="${1:-$ROOT/dist/sbom.cdx.json}"
mkdir -p "$(dirname "$OUT")"

# Render through Python's json module: interpolating values into a heredoc
# would produce malformed/injected JSON for any value containing a quote
# or a control character.
export VERSION BUILD COMMIT TIMESTAMP
export LIBTORRENT_VERSION LIBTORRENT_SHA256 LIBTORRENT_URL
export OPENSSL_VERSION OPENSSL_SHA256 OPENSSL_URL
export BOOST_VERSION BOOST_SHA256 BOOST_URL
export GEOIP_VERSION GEOIP_SHA256 GEOIP_URL
export VERTEX_MIN_MACOS VERTEX_ARCH
python3 - "$OUT" <<'PYEOF'
import json
import os
import sys


def env(name):
    return os.environ[name]


def library(name, version, sha256, url):
    return {
        "type": "library",
        "name": name,
        "version": version,
        "hashes": [{"alg": "SHA-256", "content": sha256}],
        "externalReferences": [{"type": "distribution", "url": url}],
    }


bom = {
    "bomFormat": "CycloneDX",
    "specVersion": "1.5",
    "version": 1,
    "metadata": {
        "timestamp": env("TIMESTAMP"),
        "tools": [{"vendor": "Vertex", "name": "generate-sbom.sh", "version": "1"}],
        "component": {
            "type": "application",
            "name": "Vertex",
            "version": env("VERSION"),
            "properties": [
                {"name": "vertex:build", "value": env("BUILD")},
                {"name": "vertex:commit", "value": env("COMMIT")},
                {"name": "vertex:minimum_macos", "value": env("VERTEX_MIN_MACOS")},
                {"name": "vertex:architecture", "value": env("VERTEX_ARCH")},
            ],
        },
    },
    "components": [
        library(
            "libtorrent-rasterbar",
            env("LIBTORRENT_VERSION"),
            env("LIBTORRENT_SHA256"),
            env("LIBTORRENT_URL"),
        ),
        library(
            "openssl",
            env("OPENSSL_VERSION"),
            env("OPENSSL_SHA256"),
            env("OPENSSL_URL"),
        ),
        library(
            "boost",
            env("BOOST_VERSION"),
            env("BOOST_SHA256"),
            env("BOOST_URL"),
        ),
        {
            "type": "data",
            "name": "dbip-country-lite",
            "version": env("GEOIP_VERSION"),
            "licenses": [{"license": {"id": "CC-BY-4.0"}}],
            "hashes": [{"alg": "SHA-256", "content": env("GEOIP_SHA256")}],
            "externalReferences": [{"type": "distribution", "url": env("GEOIP_URL")}],
        },
    ],
}

with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump(bom, fh, indent=2)
    fh.write("\n")
PYEOF

echo "✓ SBOM: $OUT"
