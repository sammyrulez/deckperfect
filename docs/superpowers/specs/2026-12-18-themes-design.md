# Four new bundled themes: Zodiak, Folio, Signal, Rally

**Date:** 18 December 2026
**Status:** implemented

## Intent

Deckset's release note: "Meet four new themes — Zodiak, Folio, Signal, and Rally —
with distinctive typography and color palettes. Choose a theme." `deckperfect`
bundles only `plain`, `dark` and `ink`. A deck that says `theme: Zodiak, 2` today
silently falls back to `plain`. This feature adds four bundled themes with those
names, each with several colour variants, so that such a deck renders with a theme
of that name and character.

## Goals

1. `zodiak`, `folio`, `signal`, `rally` are bundled themes, selected with `-t` and
   with `theme:` in the deck, written in the same JSON theme format as the existing
   ones and resolved by the same loader and the same cascade
   (`base` → `4-by-3` → `has-footer` → `split` → `only-header` → `only-quote` → the
   combined groups).
2. Four colour variants each, selected with `-v n` or `theme: Name, n` (1-based).
3. Each theme has its own typography and palette, clearly distinct from the others
   and from `plain`/`dark`/`ink`.
4. Free fonts only, declared in `OpenFontCatalog` with system fallbacks, so the
   themes look right with nothing installed and better with the free fonts.
5. Body text meets WCAG AA (4.5:1) against the background in every variant; the
   tests enforce it, for small text (footer, slide number, footnote) too.
6. Theme names are case-insensitive from both `-t` and `theme:`.

## Non-goals

- **Reproducing Deckset's Zodiak, Folio, Signal, Rally.** Their look is not public
  and their files are proprietary: these are original designs that only share the
  names. The variant names and their count are ours too.
- **YAML frontmatter.** Another branch reworks the preamble; `theme:` already works
  as a plain command and nothing changes there.
- **New stylesheet features** (rules, decorations, background shapes). The themes
  use only what the JSON format and the renderer already support.

## Deckset behaviour reproduced

- *Choosing a theme* (`customization/03-built-in-themes`): "Use the theme name shown
  in the picker. The number is the color swatch's position, starting at 1 from the
  left." → `theme: Zodiak, 2` selects the second variant, as `-v 2` does.
- *Configuration commands* (`customization/01-configuration-commands`): the theme
  command is global, `theme: Fira` or `theme: Fira, 3`; its YAML example uses
  `theme: Zodiak, 1`, which confirms the name.

`DeckParser` already reads `theme: Name` and `theme: Name, n`, and
`BuiltInThemes.theme(named:)` already lowercases the name and drops spaces. What was
missing is the four themes and a way for the CLI to say that a `-t` name does not
exist.

## The four designs

| Theme | Character | Headers | Body | Code / labels | Variants |
|---|---|---|---|---|---|
| Zodiak | celestial, editorial; high-contrast display serif, centred title and quote slides, ✦ bullets | Zodiak (Fontshare, ITF-FFL) → Didot, Bodoni 72 | DM Sans → Helvetica Neue | IBM Plex Mono → Menlo | nocturne, vellum, eclipse, rose |
| Folio | a well-set book; one serif throughout, small tracked capitals for sub-heads, italic quotes, en-dash bullets | Newsreader → Charter, Hoefler Text | Newsreader | IBM Plex Mono | ivory, sage, library, harbour |
| Signal | technical, instrument panel; grotesk titles, monospaced uppercase labels, content anchored at the top | Space Grotesk → Avenir Next | IBM Plex Sans → Helvetica Neue | IBM Plex Mono (h2–h6, footer, numbers) | terminal, beacon, hazard, radar |
| Rally | sports poster; very condensed uppercase titles at huge sizes, saturated grounds | League Gothic → DIN Condensed, Impact | Barlow → Avenir Next Condensed | Space Mono | varsity, flare, pitch, chalk |

Every variant defines all the text roles (paragraph, headers, strong, emphasis,
quote, author, link, footer, slide number, footnote, table separator, the five
code colours and the `header.strong` / `header.emphasis` overrides), so nothing is
left to the automatic black/white default.

## Approach

The four themes live in a new file, `BuiltInThemes+Signature.swift`, as JSON strings
built by two small helpers: one emits the stylesheet cascade, one emits a variant from
a handful of named colours. `BuiltInThemes.swift` only gains the names and the
switch cases. `BuiltInThemes.canonicalName(_:)` (public) normalises a name (case,
spaces) and returns `nil` for unknown ones; the CLI uses it to reject an unknown
`-t` with the list of names, while a deck's `theme:` naming a theme we do not bundle
still falls back to `plain` as before (a deck written for Deckset may name any of its
themes).

New catalogue rows: `Space Grotesk`, `IBM Plex Sans`, `Barlow` (all OFL-1.1, Google
Fonts). `Zodiak` was already there. `Scripts/fetch-open-fonts.sh` gains Space
Grotesk and Barlow, and Zodiak moves from "by hand" to the foundries list: Fontshare
serves a stable zip (`api.fontshare.com/v2/fonts/download/zodiak`). The archive
contains the same fonts as OTF and web TTF; the script now skips the web folder so
the same PostScript names are not installed twice.

Background photos get a filter of each theme's own, using the existing filter
pipelines: Zodiak `blur` under a veil of the background colour, Folio and Rally
`overlay` (a wash of the background colour), Signal `pixel` at a fixed 0.78 opacity.
Each variant declares its veil as `"filter": "#RRGGBBAA"`, lighter grounds with a
stronger wash, so that the text on a photo keeps its contrast.

### Two engine fixes the designs needed

Looking at the renders exposed two defects that any theme with these typographic
choices would hit; both are fixed in the engine, with tests, and
`Scripts/pdf-regression.sh homebrew` shows the existing example decks unchanged:

1. **Centred text was not centred.** `TextBlock` measured its frame as narrow as the
   widest line, so CoreText centred each line inside that frame and the frame sat at
   the left margin (a wrapped centred title had its second line centred under the
   first, both pinned left). A block whose paragraphs are centred, right-aligned or
   justified now keeps the full width it was given; unbounded measuring passes
   (`width: .greatestFiniteMagnitude`) keep the natural width.
2. **A small header under a large one collided with it.** The header→header gap is
   0.42 × the size of the *following* header: under a 92 pt title a 20 pt small-caps
   label got 8 pt, less than the title's descenders. The gap between two headers now
   never drops below 0.25 × the size of the header above. Between comparable sizes
   (plain: 58 → 44) nothing changes.

### Alternatives rejected

- **One shared stylesheet with only fonts and colours changing**, as `plain`/`dark`/
  `ink` do. It cannot give "distinctive typography": letter case, tracking, header
  scale, layout anchoring and quote treatment are what make the four different.
- **Theme files on disk (`.dstheme`) loaded at run time.** The bundled themes are
  Swift strings so that the binary is self-contained; the same applies here.
- **A hard error for an unknown `theme:` in the deck.** Decks written for Deckset name
  its other themes (Fira, Ledger…); failing them would be a regression.

## Decisions taken without the user

1. Four variants per theme, with our own names (nocturne, vellum, eclipse, rose;
   ivory, sage, library, harbour; terminal, beacon, hazard, radar; varsity, flare,
   pitch, chalk). Deckset does not publish its swatches.
2. Typefaces: Zodiak for Zodiak (the name invites it, and it is free under the ITF
   Free Font License); Newsreader for Folio; Space Grotesk + IBM Plex Sans + IBM Plex
   Mono for Signal; League Gothic + Barlow + Space Mono for Rally. All free; the
   fallbacks are families that ship with macOS and keep the character
   (Didot, Charter, Avenir Next, DIN Condensed).
3. Contrast threshold: 4.5:1 for every text role except the code comment colour
   (3:1, it is deliberately recessive) and the header roles (3:1, large text). The
   test suite checks every variant.
4. `-t unknown` becomes an error listing the bundled names; `theme: Unknown` in a
   deck still falls back to `plain` silently, as before.
5. `theme:` handling in `DeckParser` is not touched: it already parses `Name, n`.
6. Image filters per theme (blur, overlay, pixel, overlay) and the strength of the
   veil per variant (0.55–0.78), tuned by eye on `Examples/showcase.md`.
7. The two engine fixes above, kept minimal and limited to centred/right/justified
   blocks and to header→header gaps.
8. `Scripts/fetch-open-fonts.sh`: Zodiak is now downloaded from Fontshare's zip. The
   Google Fonts endpoint the script uses (`fonts.google.com/download?family=`) no
   longer returns a zip — a pre-existing problem for every Google family, not fixed
   here; Space Grotesk and Barlow were added to that list like the others.
9. Signal anchors body slides at the top (`leftAlignedLayout`) but centres
   header-only slides; Zodiak centres header-only and quote slides
   (`centeredLayout`). Existing layouts, no new code.
