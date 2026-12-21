#!/bin/bash
# Compares the PDF of the decks in Examples/ between a reference revision and
# the working tree: the constraint is that the render of existing decks does not
# change.
#
#   Scripts/pdf-regression.sh [revision]        # default: the merge-base with main
#
# The comparison ignores /ModDate, /CreationDate and /ID, which change at every
# render. It takes a couple of minutes: it builds in release twice.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
base="${1:-$(git -C "$root" merge-base main HEAD)}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "reference: $base"
mkdir -p "$work/base"
git -C "$root" archive "$base" | tar -x -C "$work/base"

echo "— building the reference"
(cd "$work/base" && swift build -c release >/dev/null)
echo "— building the working tree"
(cd "$root" && swift build -c release >/dev/null)

# Strips the fields that change at every render, then compares the bytes.
normalize() {
    python3 - "$1" <<'PY'
import hashlib, re, sys
data = open(sys.argv[1], 'rb').read()
for pattern in (rb'/ModDate\s*\([^)]*\)', rb'/CreationDate\s*\([^)]*\)', rb'/ID\s*\[[^]]*\]'):
    data = re.sub(pattern, b'', data)
print(hashlib.sha256(data).hexdigest())
PY
}

# A revision older than the rename still builds a binary called `deckrender`.
base_bin="$work/base/.build/release/deckperfect"
[ -x "$base_bin" ] || base_bin="$work/base/.build/release/deckrender"

status=0
for deck in "$root"/Examples/*.md; do
    name="$(basename "$deck" .md)"
    "$base_bin" "$deck" -o "$work/$name-base.pdf" >/dev/null 2>&1 || true
    "$root/.build/release/deckperfect" "$deck" -o "$work/$name-head.pdf" >/dev/null 2>&1 || true
    if [ ! -f "$work/$name-base.pdf" ] || [ ! -f "$work/$name-head.pdf" ]; then
        echo "DIFFERENT $name: one render produced no PDF"
        status=1
        continue
    fi
    if [ "$(normalize "$work/$name-base.pdf")" = "$(normalize "$work/$name-head.pdf")" ]; then
        echo "same      $name"
    else
        echo "DIFFERENT $name ($(stat -f%z "$work/$name-base.pdf") → $(stat -f%z "$work/$name-head.pdf") bytes)"
        status=1
    fi
done
exit $status
