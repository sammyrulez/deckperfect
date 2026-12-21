#!/usr/bin/env bash
#
# Downloads the JavaScript engines `deckperfect` uses for formulas, code
# highlighting and diagrams. They are not in the repository: they are
# third-party libraries weighing a few megabytes, and keeping them out leaves
# the choice of version to you.
#
# Everything comes from public sources — the npm registry and GitHub — and
# everything is free: BSD-3-Clause (highlight.js), MIT (Mermaid), Apache-2.0
# (MathJax), ISC (D3 and Observable Plot). The licences are copied next to the
# files.
#
# `observable-plot.js` is the public Observable Plot UMD build with D3 in front
# of it, concatenated: the charts run in the same headless WebKit page that
# vectorises them, so the real DOM of the page is all Plot needs.
#
# Usage:
#   Scripts/fetch-engines.sh                 # downloads into ./Engines
#   Scripts/fetch-engines.sh ~/deckperfect-engines
#   Scripts/fetch-engines.sh --list          # says what it would download, and from where
#
set -euo pipefail

# Pinned versions: «the latest» changes its API one day and the render breaks
# without anyone having touched a thing. These are the verified ones.
HLJS_VERSION="11.12.0"
MERMAID_VERSION="12.2.0"
MATHJAXSWIFT_TAG="v3.5.0"
D3_VERSION="7.9.2"
PLOT_VERSION="0.6.19"

HLJS_URL="https://registry.npmjs.org/@highlightjs/cdn-assets/-/cdn-assets-${HLJS_VERSION}.tgz"
MERMAID_URL="https://registry.npmjs.org/mermaid/-/mermaid-${MERMAID_VERSION}.tgz"
MATHJAX_URL="https://raw.githubusercontent.com/colinc86/MathJaxSwift/${MATHJAXSWIFT_TAG}/Sources/MathJaxSwift/Resources/mjn/dist/svg.bundle.js"
D3_URL="https://registry.npmjs.org/d3/-/d3-${D3_VERSION}.tgz"
PLOT_URL="https://registry.npmjs.org/@observablehq/plot/-/plot-${PLOT_VERSION}.tgz"
MATHJAX_LICENSE_URL="https://raw.githubusercontent.com/colinc86/MathJaxSwift/${MATHJAXSWIFT_TAG}/Sources/MathJaxSwift/Resources/mjn/dist/svg.bundle.js.LICENSE.txt"

DEST="Engines"
LIST=0

while [ $# -gt 0 ]; do
  case "$1" in
    --list) LIST=1 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) DEST="$1" ;;
  esac
  shift
done

if [ "$LIST" = 1 ]; then
  cat <<EOF
destination: $DEST

  mathjax-svg.js      MathJaxSwift $MATHJAXSWIFT_TAG, Apache-2.0
                      $MATHJAX_URL
  highlight.js        highlight.js $HLJS_VERSION, BSD-3-Clause — the common build
                      plus every language, concatenated
                      $HLJS_URL
  highlight-styles/   the .css themes from the same package
  mermaid.js          Mermaid $MERMAID_VERSION, MIT
                      $MERMAID_URL

  observable-plot.js  D3 $D3_VERSION + Observable Plot $PLOT_VERSION, ISC — the UMD
                      builds, concatenated
                      $D3_URL
                      $PLOT_URL
EOF
  exit 0
fi

command -v curl >/dev/null || { echo "curl is required" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$DEST/highlight-styles" "$DEST/licenses"

echo "→ MathJax (MathJaxSwift $MATHJAXSWIFT_TAG)"
curl -sSL --fail "$MATHJAX_URL" -o "$DEST/mathjax-svg.js"
curl -sSL --fail "$MATHJAX_LICENSE_URL" -o "$DEST/licenses/mathjax.txt"

echo "→ highlight.js $HLJS_VERSION"
curl -sSL --fail "$HLJS_URL" -o "$WORK/hljs.tgz"
tar xzf "$WORK/hljs.tgz" -C "$WORK"
# The ready-made build covers some forty languages; the others live in separate
# files that call `hljs.registerLanguage` on the global. Concatenating them
# gives the complete bundle — 194 languages.
cp "$WORK/package/highlight.min.js" "$DEST/highlight.js"
for language in "$WORK/package/languages"/*.min.js; do
  printf '\n;' >> "$DEST/highlight.js"
  cat "$language" >> "$DEST/highlight.js"
done
# The styles: the readable .css, not the .min.css, plus the two background
# images a couple of themes carry with them.
find "$WORK/package/styles" -maxdepth 1 -type f \
  \( -name '*.css' -o -name '*.png' -o -name '*.jpg' \) ! -name '*.min.css' \
  -exec cp {} "$DEST/highlight-styles/" \;
cp "$WORK/package/LICENSE" "$DEST/licenses/highlight.js.txt"

echo "→ Mermaid $MERMAID_VERSION"
curl -sSL --fail "$MERMAID_URL" -o "$WORK/mermaid.tgz"
tar xzf "$WORK/mermaid.tgz" -C "$WORK" package/dist/mermaid.min.js package/LICENSE
cp "$WORK/package/dist/mermaid.min.js" "$DEST/mermaid.js"
cp "$WORK/package/LICENSE" "$DEST/licenses/mermaid.txt"

echo "→ Observable Plot $PLOT_VERSION (with D3 $D3_VERSION)"
mkdir -p "$WORK/d3" "$WORK/plot"
curl -sSL --fail "$D3_URL" -o "$WORK/d3.tgz"
curl -sSL --fail "$PLOT_URL" -o "$WORK/plot.tgz"
tar xzf "$WORK/d3.tgz" -C "$WORK/d3" package/dist/d3.min.js package/LICENSE
tar xzf "$WORK/plot.tgz" -C "$WORK/plot" package/dist/plot.umd.min.js package/LICENSE
# The UMD build of Plot reads `d3` from the global object: D3 goes first.
cat "$WORK/d3/package/dist/d3.min.js" > "$DEST/observable-plot.js"
printf '\n;' >> "$DEST/observable-plot.js"
cat "$WORK/plot/package/dist/plot.umd.min.js" >> "$DEST/observable-plot.js"
cp "$WORK/d3/package/LICENSE" "$DEST/licenses/d3.txt"
cp "$WORK/plot/package/LICENSE" "$DEST/licenses/observable-plot.txt"

echo
echo "done: $DEST"
ls -lh "$DEST" | tail -n +2 | awk '{printf "  %-22s %s\n", $9, $5}'
echo "  highlight-styles/      $(find "$DEST/highlight-styles" -name '*.css' | wc -l | tr -d ' ') themes"
cat <<EOF

to use this directory:
  deckperfect talk.md --engines "$DEST"
  export DECKPERFECT_ENGINES="$DEST"
EOF
