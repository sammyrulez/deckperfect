#!/usr/bin/env bash
#
# Downloads and installs the free fonts that stand in for the proprietary
# families the commercial themes ask for, so that `deckperfect` can render those
# themes with the right typography instead of a system fallback.
#
# No proprietary font is downloaded: everything here is OFL-1.1, Apache-2.0 or
# ITF-FFL-1.0. The two commercial families (Trim Mono, Trim Poster) are not
# here: for those, deckperfect uses Anybody and IBM Plex Mono as look-alikes.
#
# Usage:
#   Scripts/fetch-open-fonts.sh            # shows what it would do
#   Scripts/fetch-open-fonts.sh --install  # downloads and installs into ~/Library/Fonts
#   Scripts/fetch-open-fonts.sh --install --only "Fira Code,Inter"
#
set -euo pipefail

DEST="${FONT_DEST:-$HOME/Library/Fonts}"
INSTALL=0
ONLY=""

while [ $# -gt 0 ]; do
  case "$1" in
    --install) INSTALL=1 ;;
    --only) ONLY="$2"; shift ;;
    --dest) DEST="$2"; shift ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# Families on Google Fonts: fetched from the official download endpoint.
GOOGLE_FAMILIES=(
  "Alegreya" "Alegreya Sans" "Amatic SC" "Anonymous Pro" "Cookie" "DM Sans"
  "Fira Code" "Fira Mono" "Fira Sans" "Fraunces" "IBM Plex Mono" "IBM Plex Sans"
  "IBM Plex Serif" "Inconsolata" "Inter" "Lato" "League Gothic"
  "Libre Baskerville" "Libre Franklin" "Merriweather" "Newsreader"
  "Pixelify Sans" "Playpen Sans" "Plus Jakarta Sans" "PT Mono" "PT Sans"
  "PT Serif" "Rakkas" "Roboto" "Source Code Pro" "Space Grotesk" "Space Mono" "Syncopate"
  "Titillium Web" "Vollkorn" "Work Sans" "Delicious Handrawn" "Barlow"
)

# Families hosted by the foundry: "name|archive url".
REPO_FAMILIES=(
  "Anybody|https://github.com/Etcetera-Type-Co/Anybody/archive/refs/heads/main.zip"
  "Cyrulik|https://github.com/warszawskie-kroje/cyrulik/archive/refs/heads/main.zip"
  "Nocturne Serif|https://github.com/warszawskie-kroje/nocturne/archive/refs/heads/main.zip"
  "Ostrich Sans|https://github.com/theleagueof/ostrich-sans/archive/refs/heads/master.zip"
  "Source Sans 3|https://github.com/adobe-fonts/source-sans/archive/refs/heads/release.zip"
  "Zodiak|https://api.fontshare.com/v2/fonts/download/zodiak"
)

# To be fetched by hand: no stable URL a script can download.
MANUAL=(
  "Droid Sans Mono|Apache-2.0|https://android.googlesource.com/platform/frameworks/base/+/refs/heads/master/data/fonts/DroidSansMono.ttf"
  "Source Sans Pro|OFL-1.1|https://github.com/adobe-fonts/source-sans/releases (tag 2.x)"
)

wanted() {
  [ -z "$ONLY" ] && return 0
  case ",$ONLY," in (*",$1,"*) return 0 ;; esac
  return 1
}

if [ "$INSTALL" -eq 0 ]; then
  echo "Preview — nothing will be downloaded. Add --install to go ahead."
  echo
  echo "Destination: $DEST"
  echo
  echo "From Google Fonts (${#GOOGLE_FAMILIES[@]}):"
  printf '  · %s\n' "${GOOGLE_FAMILIES[@]}"
  echo
  echo "From the foundries (${#REPO_FAMILIES[@]}):"
  for item in "${REPO_FAMILIES[@]}"; do echo "  · ${item%%|*}"; done
  echo
  echo "To be downloaded by hand:"
  for item in "${MANUAL[@]}"; do
    IFS='|' read -r name lic url <<< "$item"
    printf '  · %-18s %-12s %s\n' "$name" "$lic" "$url"
  done
  exit 0
fi

mkdir -p "$DEST"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

installed=0
failed=()

install_from_zip() {
  local label="$1" zip="$2" dir="$WORK/x$RANDOM"
  mkdir -p "$dir"
  if ! unzip -qq -o "$zip" -d "$dir" 2>/dev/null; then
    failed+=("$label (unreadable archive)"); return
  fi
  # Static files are preferred: variable ones confuse weight matching in CoreText.
  local count=0
  while IFS= read -r -d '' font; do
    case "$(basename "$font")" in
      *VariableFont*|*\[*\]*|*-Variable.*|*-VariableItalic.*) continue ;;
    esac
    # Fontshare archives repeat the desktop fonts as web fonts: same names, skip them.
    case "$font" in
      */WEB/*) continue ;;
    esac
    cp -f "$font" "$DEST/" && count=$((count + 1))
  done < <(find "$dir" \( -iname '*.ttf' -o -iname '*.otf' \) -print0)
  if [ "$count" -eq 0 ]; then
    # No static ones: fall back on the variable fonts.
    while IFS= read -r -d '' font; do
      cp -f "$font" "$DEST/" && count=$((count + 1))
    done < <(find "$dir" \( -iname '*.ttf' -o -iname '*.otf' \) -print0)
  fi
  if [ "$count" -gt 0 ]; then
    echo "  ✓ $label — $count files"
    installed=$((installed + 1))
  else
    failed+=("$label (no font in the archive)")
  fi
}

echo "Google Fonts →  $DEST"
for family in "${GOOGLE_FAMILIES[@]}"; do
  wanted "$family" || continue
  slug="${family// /%20}"
  zip="$WORK/${family// /_}.zip"
  if curl -fsSL --retry 2 -o "$zip" "https://fonts.google.com/download?family=$slug"; then
    install_from_zip "$family" "$zip"
  else
    failed+=("$family (download failed)")
  fi
done

echo
echo "Foundries →  $DEST"
for item in "${REPO_FAMILIES[@]}"; do
  IFS='|' read -r family url <<< "$item"
  wanted "$family" || continue
  zip="$WORK/${family// /_}.zip"
  if curl -fsSL --retry 2 -o "$zip" "$url"; then
    install_from_zip "$family" "$zip"
  else
    failed+=("$family (download failed)")
  fi
done

echo
echo "$installed families installed into $DEST"
if [ ${#failed[@]} -gt 0 ]; then
  echo
  echo "Failed:"
  printf '  · %s\n' "${failed[@]}"
fi
echo
echo "To be downloaded by hand:"
for item in "${MANUAL[@]}"; do
  IFS='|' read -r name lic url <<< "$item"
  printf '  · %-18s %-12s %s\n' "$name" "$lic" "$url"
done
echo
echo "Check with:  deckperfect --fonts"
