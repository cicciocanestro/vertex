#!/usr/bin/env bash
set -euo pipefail

# Verifies that the facts stated in the live documentation still match the
# repository: version, test count, coverage floor, dependency versions,
# supported platform, relative links, cited scripts and the changelog shape.
#
# Scope: README.md, README.it.md, HANDOFF.txt, THIRD_PARTY_NOTICES.md and the
# top section of CHANGELOG.md. Historical documents (release sections of
# CHANGELOG.md, docs/adr/, TEST_RETE.md) are snapshots by design: their numbers
# describe the state of that release and are deliberately not checked here.
#
# Every check reports the file, the claim it found and the value it expected,
# so a failure tells you which sentence to edit instead of just that "docs
# differ".

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# shellcheck source=Scripts/app.env
source "$ROOT/Scripts/app.env"
# shellcheck source=Scripts/deps.env
source "$ROOT/Scripts/deps.env"

# HANDOFF.txt is a local-only document (excluded from Git on purpose): the
# checks that read it still run on a developer machine and are skipped in CI.
HANDOFF="HANDOFF.txt"
if [ ! -f "$HANDOFF" ]; then
    HANDOFF=""
fi

DOC_FILES=(README.md README.it.md)
if [ -n "$HANDOFF" ]; then
    DOC_FILES+=("$HANDOFF")
fi
for extra in docs/*.md docs/adr/*.md; do
    [ -f "$extra" ] && DOC_FILES+=("$extra")
done

FAILURES=0

fail() {
    printf '✗ %s\n' "$*" >&2
    FAILURES=$((FAILURES + 1))
}

ok() {
    printf '  %s\n' "$*"
}

# Prints the first capture group of the first line in $1 matching the extended
# regex $2, or nothing when the pattern is absent.
first_match() {
    local file="$1" pattern="$2"
    grep -oE "$pattern" "$file" 2>/dev/null | head -1 | sed -E "s/$pattern/\1/" || true
}

plist_value() {
    /usr/libexec/PlistBuddy -c "Print :$1" Resources/Info.plist 2>/dev/null || true
}

echo "→ Controllo allineamento della documentazione…"

# --- 1. Version: Info.plist, bridge fallback and the top changelog section ----
VERSION_PLIST="$(plist_value CFBundleShortVersionString)"
VERSION_BUILD="$(plist_value CFBundleVersion)"
VERSION_BRIDGE="$(
    sed -n 's/.*app_version && \*app_version) ? app_version : "\([0-9][0-9.]*\)".*/\1/p' \
        Sources/CTorrent/vertex_torrent.cpp | head -1
)"
VERSION_CHANGELOG="$(
    # The newest *released* section, skipping an optional leading [Unreleased].
    grep -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' CHANGELOG.md | head -1 |
        sed -E 's/^## \[([0-9.]+)\]/\1/'
)"

if [ -z "$VERSION_PLIST" ]; then
    fail "Resources/Info.plist: CFBundleShortVersionString assente"
elif ! [[ "$VERSION_BUILD" =~ ^[0-9]+$ ]]; then
    fail "Resources/Info.plist: CFBundleVersion non numerico ('${VERSION_BUILD}')"
elif [ "$VERSION_PLIST" != "$VERSION_BRIDGE" ]; then
    fail "versione disallineata: Info.plist ${VERSION_PLIST} ≠ fallback del bridge ${VERSION_BRIDGE} (Sources/CTorrent/vertex_torrent.cpp)"
elif [ "$VERSION_PLIST" != "$VERSION_CHANGELOG" ]; then
    fail "versione disallineata: Info.plist ${VERSION_PLIST} ≠ prima sezione di CHANGELOG.md ${VERSION_CHANGELOG}"
else
    ok "versione ${VERSION_PLIST} (build ${VERSION_BUILD}) coerente tra Info.plist, bridge e CHANGELOG"
fi

# --- 2. Test count cited in both READMEs -------------------------------------
TESTS_REAL="$(grep -h -c 'TestRunner\.run("' Tests/VertexTests/*.swift | awk '{s += $1} END {print s}')"
for pair in "README.md:\(([0-9]+) tests\)" "README.it.md:\(([0-9]+) test\)"; do
    file="${pair%%:*}"
    pattern="${pair#*:}"
    cited="$(first_match "$file" "$pattern" | grep -oE '[0-9]+' | head -1 || true)"
    if [ -z "$cited" ]; then
        fail "${file}: nessun conteggio test trovato (atteso: '(${TESTS_REAL} tests)' o equivalente)"
    elif [ "$cited" != "$TESTS_REAL" ]; then
        fail "${file}: dichiara ${cited} test, la suite ne ha ${TESTS_REAL} (TestRunner.run in Tests/VertexTests/*.swift)"
    else
        ok "${file}: ${cited} test"
    fi
done

# --- 3. Coverage floor cited in both READMEs ---------------------------------
FLOOR_REAL="$(grep -o 'VERTEX_MIN_COVERAGE:-[0-9]*' Scripts/run-tests.sh | head -1 | sed 's/^VERTEX_MIN_COVERAGE:-//')"
for pair in "README.md:coverage floor \(([0-9]+)%" "README.it.md:soglia di copertura \(([0-9]+)%"; do
    file="${pair%%:*}"
    pattern="${pair#*:}"
    cited="$(first_match "$file" "$pattern")"
    if [ -z "$FLOOR_REAL" ]; then
        fail "Scripts/run-tests.sh: soglia VERTEX_MIN_COVERAGE non trovata"
    elif [ -z "$cited" ]; then
        fail "${file}: soglia di copertura non citata (attesa: '${FLOOR_REAL}%')"
    elif [ "$cited" != "$FLOOR_REAL" ]; then
        fail "${file}: dichiara una soglia del ${cited}%, Scripts/run-tests.sh impone ${FLOOR_REAL}%"
    else
        ok "${file}: soglia di copertura ${cited}%"
    fi
done

# --- 4. Pinned dependency versions -------------------------------------------
for entry in "libtorrent:${LIBTORRENT_VERSION}" "OpenSSL:${OPENSSL_VERSION}" "Boost:${BOOST_VERSION}"; do
    name="${entry%%:*}"
    version="${entry#*:}"
    if [ -z "$version" ]; then
        fail "Scripts/deps.env: versione ${name} non trovata"
    elif ! grep -q "${name}.*${version}\|${version}.*${name}" THIRD_PARTY_NOTICES.md; then
        fail "THIRD_PARTY_NOTICES.md: manca ${name} ${version} (fissata in Scripts/deps.env)"
    else
        ok "THIRD_PARTY_NOTICES.md: ${name} ${version}"
    fi
done

# README states the engine major.minor, which must match the pinned version.
LIBTORRENT_MAJOR_MINOR="${LIBTORRENT_VERSION%.*}"
for file in README.md README.it.md; do
    if ! grep -q "libtorrent ${LIBTORRENT_MAJOR_MINOR}" "$file"; then
        fail "${file}: non cita 'libtorrent ${LIBTORRENT_MAJOR_MINOR}' (versione fissata: ${LIBTORRENT_VERSION})"
    fi
done

# --- 5. Supported platform ---------------------------------------------------
for file in README.md README.it.md; do
    if ! grep -q "macOS ${VERTEX_MIN_MACOS}" "$file"; then
        fail "${file}: non dichiara 'macOS ${VERTEX_MIN_MACOS}' (Scripts/app.env: VERTEX_MIN_MACOS)"
    fi
    if ! grep -q "(${VERTEX_ARCH})" "$file"; then
        fail "${file}: non dichiara l'architettura '(${VERTEX_ARCH})' (Scripts/app.env: VERTEX_ARCH)"
    fi
done
ok "piattaforma dichiarata: macOS ${VERTEX_MIN_MACOS} ${VERTEX_ARCH}"

# --- 6. Formatting constraints cited in HANDOFF ------------------------------
FORMAT_LENGTH="$(python3 -c 'import json;print(json.load(open(".swift-format"))["lineLength"])' 2>/dev/null || true)"
FORMAT_SPACES="$(python3 -c 'import json;print(json.load(open(".swift-format"))["indentation"]["spaces"])' 2>/dev/null || true)"
if [ -z "$FORMAT_LENGTH" ] || [ -z "$FORMAT_SPACES" ]; then
    fail ".swift-format: impossibile leggere lineLength/indentation"
elif [ -z "$HANDOFF" ]; then
    ok "HANDOFF.txt assente (documento locale): controllo del formato citato saltato"
elif ! grep -q "${FORMAT_SPACES} spazi e ${FORMAT_LENGTH} colonne" "$HANDOFF"; then
    fail "HANDOFF.txt: non cita il formato reale (${FORMAT_SPACES} spazi e ${FORMAT_LENGTH} colonne)"
else
    ok "HANDOFF.txt: formato ${FORMAT_SPACES} spazi / ${FORMAT_LENGTH} colonne"
fi

# --- 7. Changelog shape: dated and bilingual, [Unreleased] allowed on top ----
TOP_HEADING="$(grep -m1 '^## \[' CHANGELOG.md || true)"
TOP_SECTION="$(
    awk '/^## \[/ { if (found) exit; found = 1 } found { print }' CHANGELOG.md
)"
TOP_BILINGUAL=1
# Here-strings, not pipes: with `pipefail` a `printf | grep -q` can report a
# spurious failure when grep exits before the write completes.
grep -q '^### English$' <<<"$TOP_SECTION" || TOP_BILINGUAL=0
grep -q '^### Italiano$' <<<"$TOP_SECTION" || TOP_BILINGUAL=0
TOP_DATED=0
grep -qE '^## \[[0-9]+\.[0-9]+\.[0-9]+\] — [0-9]{4}-[0-9]{2}-[0-9]{2}$' <<<"$TOP_HEADING" && TOP_DATED=1

if [ "$TOP_HEADING" = "## [Unreleased]" ]; then
    if [ "$TOP_BILINGUAL" -ne 1 ]; then
        fail "CHANGELOG.md: la sezione [Unreleased] non è bilingue (servono '### English' e '### Italiano')"
    else
        ok "CHANGELOG.md: [Unreleased] bilingue sopra la ${VERSION_CHANGELOG}"
    fi
elif [ "$TOP_DATED" -ne 1 ]; then
    fail "CHANGELOG.md: la sezione più recente non ha il formato '## [X.Y.Z] — YYYY-MM-DD'"
elif [ "$TOP_BILINGUAL" -ne 1 ]; then
    fail "CHANGELOG.md: la sezione più recente non è bilingue (servono '### English' e '### Italiano')"
else
    ok "CHANGELOG.md: sezione più recente datata e bilingue"
fi

# --- 8. Relative links in the documentation resolve --------------------------
LINK_FAILURES=0
for doc in README.md README.it.md docs/*.md docs/adr/*.md; do
    [ -f "$doc" ] || continue
    base="$(dirname "$doc")"
    while read -r target; do
        [ -n "$target" ] || continue
        case "$target" in
            http://* | https://* | mailto:* | "#"*) continue ;;
        esac
        path="${target%%#*}"
        [ -n "$path" ] || continue
        case "$path" in
            /*) resolved="$path" ;;
            *) resolved="${base}/${path}" ;;
        esac
        if [ ! -e "$resolved" ]; then
            fail "${doc}: link relativo rotto: ${target}"
            LINK_FAILURES=$((LINK_FAILURES + 1))
        fi
    done < <(grep -oE '\]\([^)]+\)' "$doc" | sed -E 's/^\]\((.*)\)$/\1/')
done
[ "$LINK_FAILURES" -eq 0 ] && ok "link relativi nei documenti risolti"

# --- 9. Scripts cited by the documentation exist -----------------------------
SCRIPT_FAILURES=0
while read -r cited; do
    [ -n "$cited" ] || continue
    if [ ! -x "$cited" ]; then
        fail "documentazione cita ${cited}, che non esiste o non è eseguibile"
        SCRIPT_FAILURES=$((SCRIPT_FAILURES + 1))
    fi
done < <(
    grep -ohE '(build\.sh|Scripts/[a-z0-9./-]+\.(sh|py))' \
        "${DOC_FILES[@]}" 2>/dev/null | sort -u
)
[ "$SCRIPT_FAILURES" -eq 0 ] && ok "script citati dalla documentazione presenti ed eseguibili"

# --- 10. Repository paths cited by the documentation exist -------------------
# Plain-text references (HANDOFF file list, ADR pointers) are not markdown links,
# so check #8 does not see them. Ranges like `docs/adr/0001..0003.md` are prose
# shorthand and are skipped.
PATH_FAILURES=0
while read -r cited; do
    [ -n "$cited" ] || continue
    case "$cited" in
        *..*) continue ;;
    esac
    if [ ! -e "$cited" ]; then
        fail "documentazione cita ${cited}, che non esiste"
        PATH_FAILURES=$((PATH_FAILURES + 1))
    fi
done < <(
    grep -ohE '(Sources|Tests|Scripts|docs|Resources)/[A-Za-z0-9_./-]+' \
        "${DOC_FILES[@]}" 2>/dev/null | sort -u
)
[ "$PATH_FAILURES" -eq 0 ] && ok "percorsi del repository citati dalla documentazione presenti"

# --- 11. Bridge symbols cited by the documentation exist ---------------------
SYMBOL_FAILURES=0
while read -r symbol; do
    [ -n "$symbol" ] || continue
    if ! grep -q "$symbol" Sources/CTorrent/include/vertex_torrent.h; then
        fail "documentazione cita ${symbol}, assente da Sources/CTorrent/include/vertex_torrent.h"
        SYMBOL_FAILURES=$((SYMBOL_FAILURES + 1))
    fi
done < <(
    grep -ohE 'vt_[a-z0-9_]{3,}' "${DOC_FILES[@]}" 2>/dev/null | sort -u
)
[ "$SYMBOL_FAILURES" -eq 0 ] && ok "simboli vt_* citati dalla documentazione presenti nel bridge"

# --- Riepilogo ---------------------------------------------------------------
if [ "$FAILURES" -ne 0 ]; then
    printf '✗ Documentazione disallineata: %s problema/i\n' "$FAILURES" >&2
    exit 1
fi

printf '✓ Documentazione allineata al repository\n'
