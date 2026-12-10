#!/usr/bin/env bash
set -euo pipefail

# Verify the localization tables.
#
# 1. English and Italian expose the same keys, without duplicates, in both
#    Localizable.strings and InfoPlist.strings; Italian source keys are identity
#    mappings and format specifiers (%ld, %@) match across languages.
# 2. Every key used by the Swift sources exists in the tables. The scan covers
#    the runtime lookups (`L(...)`, `LF(...)`), ternary branches, and the
#    SwiftUI / component literals that are localized on purpose, so a new
#    user-facing string cannot reach a release untranslated.
# 3. Orphaned entries in Localizable.strings that no longer appear anywhere in
#    Sources/ are rejected so stale keys do not accumulate.
# 4. The bridge's explicit VT_ERR_* codes stay coherent end to end: every code
#    in the header enum has a canonical message in the `vt_error_message`
#    switch, that message is localizable or mapped by the Swift layer, and the
#    message stored at each `set_last_error` call site matches the canonical
#    one for its code, so the UI never falls back to raw Italian strings.
#

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$ROOT" <<'PY'
import os
import re
import sys

root = sys.argv[1]
en_path = os.path.join(root, "Resources/en.lproj/Localizable.strings")
it_path = os.path.join(root, "Resources/it.lproj/Localizable.strings")
en_plist_path = os.path.join(root, "Resources/en.lproj/InfoPlist.strings")
it_plist_path = os.path.join(root, "Resources/it.lproj/InfoPlist.strings")
sources = os.path.join(root, "Sources")

PAIR = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', re.MULTILINE)
SPECIFIERS = re.compile(
    r'%%|%(?:[0-9]+\$)?[-+ 0#]*[0-9*]*(?:\.[0-9*]+)?(?:hh|h|ll|l|q|z|t|j|L)?[@dDuUxXoOfeEgGcCsSpaAF]'
)
STRING_LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')

# Patterns that always produce a localization lookup at runtime.
KEY_CALLS = re.compile(
    r'\b(?:L|LF)\(\s*"((?:[^"\\]|\\.)*)"'          # L("...") / LF("...")
    r'|\b(?:Text|Button|Label|Toggle|SecureField|TextField|Menu|SectionLabel)'
    r'\(\s*"((?:[^"\\]|\\.)*)"'                     # Text("..."), Button("..."), ...
    r'|\b(?:text|title|subtitle|help):\s*"((?:[^"\\]|\\.)*)"'  # component parameters
    r'|statCell\(\s*"((?:[^"\\]|\\.)*)"'           # statCell("...", ...)
)

# Ternary expressions passed to L(...), LF(...) or localized component parameters.
TERNARY_CALLS = re.compile(
    r'(?:\b(?:L|LF)\(\s*|\b(?:text|title|subtitle|help):\s*)'
    r'[^;,{}()]*\?\s*("(?:[^"\\]|\\.)*"\s*:\s*"(?:[^"\\]|\\.)*")'
)

TITLE_KEY_BLOCK = re.compile(r'var\s+titleKey\s*:\s*String\s*\{([^}]*)\}', re.DOTALL)

HEADER_PATH = os.path.join(root, "Sources/CTorrent/include/vertex_torrent.h")
BRIDGE_DIR = os.path.join(root, "Sources/CTorrent")
BRIDGE_ENUM = re.compile(r'enum\s*\{(.*?)\};', re.DOTALL)
BRIDGE_CASE = re.compile(r'case\s+(VT_ERR_[A-Z_]+)\s*:\s*message\s*=\s*"((?:[^"\\]|\\.)*)"')
BRIDGE_SET_CALL = re.compile(
    r'set_last_error\(\s*(?:session|\(session_ptr\))\s*,\s*(VT_ERR_[A-Z_]+)\s*,\s*"((?:[^"\\]|\\.)*)"\s*\)'
)
# English technical errors produced by the bridge and intentionally surfaced
# through the lowercase substring matching of the Swift layer instead of a
# Localizable key.
BRIDGE_UNLOCALIZED = {
    "Magnet URI exceeds maximum size",
    "Torrent path is not a regular file",
    "Cannot stat torrent file",
    "Torrent file exceeds maximum size",
}

failed = False


def strip_block_comments(text):
    return re.sub(r'/\*.*?\*/', '', text, flags=re.DOTALL)


def read_table(path, label, check_identity=False):
    global failed
    try:
        raw = open(path, encoding="utf-8").read()
    except OSError as error:
        print(f"✗ Impossibile leggere {path}: {error}", file=sys.stderr)
        sys.exit(1)

    pairs = PAIR.findall(strip_block_comments(raw))
    keys = [k for k, _ in pairs]
    duplicates = sorted({key for key in keys if keys.count(key) > 1})
    if duplicates:
        failed = True
        print(f"✗ Chiavi duplicate in {label}: {', '.join(duplicates)}", file=sys.stderr)

    mapping = dict(pairs)
    if check_identity:
        non_identity = [k for k, v in pairs if k != v]
        if non_identity:
            failed = True
            print(f"✗ Chiavi non identiche in {label}: {', '.join(non_identity)}", file=sys.stderr)

    print(f"  {label}: {len(mapping)} chiavi")
    return mapping


en_map = read_table(en_path, "en")
it_map = read_table(it_path, "it", check_identity=True)
en_plist = read_table(en_plist_path, "InfoPlist (en)")
it_plist = read_table(it_plist_path, "InfoPlist (it)")

for name, left, right in [
    ("Localizable.strings", set(en_map), set(it_map)),
    ("InfoPlist.strings", set(en_plist), set(it_plist)),
]:
    only_en = sorted(left - right)
    only_it = sorted(right - left)
    if only_en:
        failed = True
        print(f"✗ {name} — presenti solo in inglese:", ", ".join(only_en), file=sys.stderr)
    if only_it:
        failed = True
        print(f"✗ {name} — presenti solo in italiano:", ", ".join(only_it), file=sys.stderr)

for key in sorted(set(en_map) & set(it_map)):
    key_specs = SPECIFIERS.findall(key)
    en_specs = SPECIFIERS.findall(en_map[key])
    it_specs = SPECIFIERS.findall(it_map[key])
    if key_specs != en_specs or key_specs != it_specs:
        failed = True
        print(
            f"✗ Format specifier non allineati per {key!r}: it={it_specs}, en={en_specs}",
            file=sys.stderr,
        )


def strip_comments(text):
    """Remove // and /* */ comments while keeping string literals intact."""
    out = []
    i = 0
    n = len(text)
    in_string = False
    in_line_comment = False
    in_block_comment = False
    while i < n:
        c = text[i]
        pair = text[i:i + 2]
        if in_line_comment:
            if c == "\n":
                in_line_comment = False
                out.append(c)
            i += 1
            continue
        if in_block_comment:
            if pair == "*/":
                in_block_comment = False
                i += 2
                continue
            if c == "\n":
                out.append(c)
            i += 1
            continue
        if in_string:
            out.append(c)
            if c == "\\":
                if i + 1 < n:
                    out.append(text[i + 1])
                i += 2
                continue
            if c == '"':
                in_string = False
            i += 1
            continue
        if pair == "//":
            in_line_comment = True
            i += 2
            continue
        if pair == "/*":
            in_block_comment = True
            i += 2
            continue
        if c == '"':
            in_string = True
            out.append(c)
            i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


SWIFT_MAPPED_CASE = re.compile(r'case\s*"((?:[^"\\]|\\.)*)"\s*:\s*return')

used = {}
mapped_cases = set()
all_source_literals = set()

# Scan Swift first
for directory, _, files in os.walk(sources):
    for name in files:
        if name.endswith(".swift"):
            path = os.path.join(directory, name)
            text = strip_comments(open(path, encoding="utf-8").read())
            base = os.path.basename(path)
            for lit in STRING_LITERAL.findall(text):
                all_source_literals.add(lit)
            for match in KEY_CALLS.finditer(text):
                key = next(group for group in match.groups() if group is not None)
                if key:
                    used.setdefault(key, set()).add(base)
            for match in TERNARY_CALLS.finditer(text):
                for lit in STRING_LITERAL.findall(match.group(1)):
                    if lit:
                        used.setdefault(lit, set()).add(base)
            for block in TITLE_KEY_BLOCK.findall(text):
                for lit in STRING_LITERAL.findall(block):
                    if lit:
                        used.setdefault(lit, set()).add(base)
            for match in SWIFT_MAPPED_CASE.finditer(text):
                mapped_cases.add(match.group(1))

# Check the bridge error codes end to end (point 4 of the header comment):
# header enum <-> vt_error_message switch <-> set_last_error call sites <->
# Swift localization.
bridge_codes = []
try:
    header_text = strip_comments(open(HEADER_PATH, encoding="utf-8").read())
    enum_match = BRIDGE_ENUM.search(header_text)
    if enum_match:
        bridge_codes = []
        for token in re.findall(r'(VT_ERR_[A-Z_]+)', enum_match.group(1)):
            if token not in bridge_codes:
                bridge_codes.append(token)
    bridge_text = ""
    for _name in sorted(os.listdir(BRIDGE_DIR)):
        if _name.endswith(".cpp"):
            bridge_text += strip_comments(open(os.path.join(BRIDGE_DIR, _name), encoding="utf-8").read()) + "\n"
except OSError as error:
    print(f"✗ Impossibile leggere il bridge C++: {error}", file=sys.stderr)
    sys.exit(1)

if not bridge_codes or "VT_ERR_NONE" not in bridge_codes:
    failed = True
    print("✗ Enum VT_ERR_* non trovato in vertex_torrent.h", file=sys.stderr)

switch_cases = BRIDGE_CASE.findall(bridge_text)
case_codes = [code for code, _ in switch_cases]
canonical = dict(switch_cases)
for code in set(case_codes):
    if case_codes.count(code) > 1:
        failed = True
        print(f"✗ Codice {code} duplicato nello switch vt_error_message", file=sys.stderr)
for code in bridge_codes:
    if code == "VT_ERR_NONE":
        continue
    if code not in canonical:
        failed = True
        print(
            f"✗ Codice {code} senza messaggio canonico in vt_error_message: "
            "l'UI mostrerebbe la stringa grezza del bridge",
            file=sys.stderr,
        )
for code, message in switch_cases:
    if code == "VT_ERR_NONE":
        continue
    if message in BRIDGE_UNLOCALIZED:
        continue
    if message not in mapped_cases and message not in en_map:
        failed = True
        print(
            f"✗ Messaggio canonico di {code} non mappato né localizzato: {message!r}",
            file=sys.stderr,
        )

for match in BRIDGE_SET_CALL.finditer(bridge_text):
    code, message = match.group(1), match.group(2)
    if code not in bridge_codes:
        failed = True
        print(f"✗ set_last_error usa un codice fuori enum: {code}", file=sys.stderr)
    if code in ("VT_ERR_NONE", "VT_ERR_UNKNOWN"):
        continue
    expected = canonical.get(code)
    if expected is not None and message != expected:
        failed = True
        print(
            f"✗ set_last_error({code}) memorizza {message!r} ma il messaggio "
            f"canonico è {expected!r}",
            file=sys.stderr,
        )
print(
    f"  bridge: {len(bridge_codes) - 1} codici VT_ERR_*, "
    f"{len(switch_cases)} messaggi canonici"
)

missing = sorted(key for key in used if key not in en_map)
print(f"  codice: {len(used)} chiavi distinte usate nei sorgenti")
if missing:
    failed = True
    for key in missing:
        files = ", ".join(sorted(used[key]))
        print(f"✗ Chiave non localizzata: {key!r} ({files})", file=sys.stderr)

orphaned = sorted(key for key in en_map if key not in all_source_literals)
if orphaned:
    failed = True
    for key in orphaned:
        print(f"✗ Chiave orfana non più presente nei sorgenti: {key!r}", file=sys.stderr)

if failed:
    sys.exit(1)

print(f"✓ Localizzazioni allineate ({len(en_map)} chiavi, 0 orfane)")
PY
