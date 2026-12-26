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

# Families on Google Fonts: fetched file by file from the manifest of the family.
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
  "Anybody|https://github.com/Etcetera-Type-Co/Anybody/archive/refs/heads/master.zip"
  "Cyrulik|https://github.com/warszawskie-kroje/cyrulik/archive/refs/heads/master.zip"
  "Nocturne Serif|https://github.com/warszawskie-kroje/nocturne/archive/refs/heads/master.zip"
  "Ostrich Sans|https://github.com/theleagueof/ostrich-sans/archive/refs/heads/master.zip"
  "Source Sans 3|https://github.com/adobe-fonts/source-sans/archive/refs/heads/release.zip"
  # Source Sans was renamed «Source Sans 3» in its 3.x releases: «Source Sans Pro»
  # is the last 2.x release.
  "Source Sans Pro|https://github.com/adobe-fonts/source-sans/releases/download/2.045R-ro/1.095R-it/source-sans-pro-2.045R-ro-1.095R-it.zip"
  "Zodiak|https://api.fontshare.com/v2/fonts/download/zodiak"
)

# Single font files on a Gitiles server (android.googlesource.com): "name|file url".
# Gitiles serves no raw file, only base64 with ?format=TEXT. Pinned to a tag,
# like the engines: a branch can move or drop the file.
GITILES_FILES=(
  "Droid Sans Mono|https://android.googlesource.com/platform/frameworks/base/+/refs/tags/android-15.0.0_r1/data/fonts/DroidSansMono.ttf"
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
  echo "From the foundries ($(( ${#REPO_FAMILIES[@]} + ${#GITILES_FILES[@]} ))):"
  for item in "${REPO_FAMILIES[@]}" "${GITILES_FILES[@]}"; do echo "  · ${item%%|*}"; done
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
  install_from_dir "$label" "$dir"
}

# Google Fonts no longer serves a zip at /download?family=… (it answers with the
# HTML of the site). /download/list returns the manifest of the family instead:
# JSON behind a `)]}'` guard line, with a URL for every font file. plutil reads
# it, so the script needs nothing beyond macOS.
fetch_google_family() {
  local family="$1" dir="$WORK/g$RANDOM" manifest="$WORK/manifest$RANDOM.json"
  mkdir -p "$dir"
  if ! curl -fsSL --retry 2 "https://fonts.google.com/download/list?family=${family// /%20}" \
       | sed '1{/^)]}/d;}' > "$manifest"; then
    failed+=("$family (download failed)"); return
  fi
  local n i name url
  if ! n="$(plutil -extract manifest.fileRefs raw -expect array "$manifest" 2>/dev/null)" || [ "$n" -eq 0 ]; then
    failed+=("$family (no font in the manifest)"); return
  fi
  for ((i = 0; i < n; i++)); do
    name="$(plutil -extract "manifest.fileRefs.$i.filename" raw "$manifest")"
    # Optical-size cuts are never installed (see install_from_dir): don't fetch them.
    case "$(basename "$name")" in
      *_[0-9]*pt-*|*_[0-9]*pt_*) continue ;;
    esac
    url="$(plutil -extract "manifest.fileRefs.$i.url" raw "$manifest")"
    mkdir -p "$dir/$(dirname "$name")"
    if ! curl -fsSL --retry 2 -o "$dir/$name" "$url"; then
      failed+=("$family (download failed: $name)"); return
    fi
  done
  install_from_dir "$family" "$dir"
}

install_from_dir() {
  local label="$1" dir="$2"
  # Static files are preferred: variable ones confuse weight matching in CoreText.
  local count=0
  while IFS= read -r -d '' font; do
    case "$(basename "$font")" in
      *VariableFont*|*\[*\]*|*-Variable.*|*-VariableItalic.*) continue ;;
      # Static cuts of an optical-size axis (Inter_18pt-Bold.ttf,
      # Fraunces_72pt_Soft-Bold.ttf) register as families of their own,
      # «Inter 18pt», so the family a theme names would not exist: such
      # families get their variable fonts instead.
      *_[0-9]*pt-*|*_[0-9]*pt_*) continue ;;
    esac
    # Fontshare archives repeat the desktop fonts as web fonts: same names, skip them.
    # Anybody keeps its superseded fonts in old/, under the plain «Anybody»
    # family; Source Sans Pro adds variable fonts in VAR/, a family of their own.
    case "$font" in
      */WEB/*|*/old/*|*/VAR/*) continue ;;
    esac
    cp -f "$font" "$DEST/" && count=$((count + 1))
  done < <(find "$dir" \( -iname '*.ttf' -o -iname '*.otf' \) -print0)
  if [ "$count" -eq 0 ]; then
    # No usable static ones: fall back on the variable fonts, never on the
    # optical-size cuts skipped above.
    while IFS= read -r -d '' font; do
      case "$(basename "$font")" in
        *_[0-9]*pt-*|*_[0-9]*pt_*) continue ;;
      esac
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
  fetch_google_family "$family"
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
for item in "${GITILES_FILES[@]}"; do
  IFS='|' read -r family url <<< "$item"
  wanted "$family" || continue
  dir="$WORK/s$RANDOM"
  mkdir -p "$dir"
  if curl -fsSL --retry 2 "$url?format=TEXT" | base64 -D > "$dir/$(basename "$url")" 2>/dev/null \
     && [ -s "$dir/$(basename "$url")" ]; then
    install_from_dir "$family" "$dir"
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
echo "Check with:  deckperfect --fonts"
