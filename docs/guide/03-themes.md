# Themes

A theme decides fonts, sizes, colours, margins, how images are filtered under
text and how each kind of slide is laid out. Each theme has one or more
**variants**: the same design in a different palette.

## The bundled themes

| Theme | Character | Variants, in order |
|---|---|---|
| `plain` | Helvetica Neue, neutral | light, warm |
| `dark` | Helvetica Neue on dark grounds | midnight, forest |
| `ink` | Georgia on paper | paper |
| `zodiak` | Zodiak display serif with DM Sans; centred title and quote slides, ✦ bullets, photos blurred under a veil | nocturne, vellum, eclipse, rose |
| `folio` | Newsreader throughout, sub-heads in tracked small capitals, italic quotes, book margins | ivory, sage, library, harbour |
| `signal` | Space Grotesk titles, IBM Plex Sans text, monospaced uppercase labels, content anchored at the top, pixellated photos | terminal, beacon, hazard, radar |
| `rally` | League Gothic capitals at poster sizes, Barlow text, saturated grounds | varsity, flare, pitch, chalk |

Variants are numbered from 1 in the order above: `Folio, 3` is *library*.
Every variant of `zodiak`, `folio`, `signal` and `rally` keeps body text at WCAG
AA contrast (4.5:1) on its background.

`plain`, `dark` and `ink` use fonts that ship with macOS. The other four want
free fonts you install once (`deckperfect-fetch-fonts --install`, see
[Fonts](06-fonts-and-engines.md#fonts)); without them they fall back on macOS
fonts of the same kind (Didot, Charter, Avenir Next, DIN Condensed) and every
render warns about it.

## Setting the theme in the deck

Put a `theme:` line among the document directives at the top:

```markdown
theme: Folio, 3
```

or in a YAML frontmatter block:

```markdown
---
theme: Folio, 3
---
```

The name ignores case and spaces (`folio`, `Folio`, `FOLIO` are the same). The
number is optional and counts from 1; without it the first variant is used.

## Overriding it from the command line

```bash
deckperfect talk.md -t signal          # another bundled theme
deckperfect talk.md -v 2               # the deck's theme, second variant
deckperfect talk.md -t rally -v 4      # both
deckperfect talk.md --theme-file Mine.dstheme
```

These change one render only; the file keeps its `theme:` line.

## How the theme is chosen

**The theme**, first match wins:

1. `--theme-file <file>`
2. `-t <name>`
3. the deck's `theme:`
4. `plain`

**The variant**, first match wins:

1. `-v <n>`
2. the number in the deck's `theme: Name, n`
3. the first variant

A variant number beyond the last variant of the theme uses the last one; there
is no warning.

Things that follow from these rules and can surprise:

- **The deck's variant number survives `-t`.** On a deck with `theme: Folio, 3`,
  `-t dark` draws `dark` with variant 3. `dark` has two variants, so you get the
  second one. Add `-v` when you switch theme from the command line.
- **An unknown name in the deck is not an error.** `theme: Keynote` (a deck
  written for another app, say) is drawn with `plain`, silently. An unknown name
  after `-t` is an error, because there it is almost certainly a typo.
- **A plain directive beats YAML.** If the deck has both a `theme:` in the
  frontmatter and a plain `theme:` line, the plain one wins.

## Choosing a theme by eye

```bash
deckperfect talk.md --choose-theme
deckperfect talk.md --choose-theme --preview-slides 1,4,9
```

A window opens with your deck in every theme and variant: one row per theme, one
thumbnail per variant, and on the right the selection shown large on up to three
of your slides. By default those are the first slide, one with body text and one
with code or images; `--preview-slides` picks them yourself.

| Action | Keys |
|---|---|
| Select | click, arrow keys |
| Choose and write it into the deck | double-click, Return |
| Leave without changes | Esc, ⌘W, ⌘Q |

The theme in effect is selected when the window opens. When you choose,
`deckperfect` writes `theme: Name, n` into the Markdown and prints it:

```
theme: Folio, 3 → /Users/you/talk.md
```

Only the theme line changes; the rest of the file stays byte for byte:

- The `theme:` in effect is replaced in place, whether it is a plain line or a
  YAML key. A YAML key keeps its spelling, its quotes and a trailing
  `# comment`.
- Other `theme:` lines that would contradict it are removed.
- If there is none, the line is added inside the frontmatter if the deck has
  one, at the top otherwise.
- If the file changed on disk while the window was open, nothing is written and
  the command exits with code 1, so your edits are never overwritten. Run it
  again.

It needs a graphical session, like `--present`. It also works on a
`.textbundle`, writing into its `text.md`.

## Theme files

`--theme-file` loads a theme in the JSON theme format, the `.dstheme` files:
an `identifier`, a `name`, a `stylesheet` of
contextual groups (`base`, `split`, `only-header`, …) and a list of `variants`
with their palettes. The loader is permissive: keys it does not know are
skipped rather than rejected.

```bash
deckperfect talk.md --theme-file ~/Themes/Mine.dstheme -v 2
```

`-v` and the deck's variant number apply to a theme file as to a bundled theme.

The easiest way to make one is to start from a bundled theme through the MCP
server: ask your assistant to clone a theme, change its colours or fonts, and
it writes the result into the theme library (see below). Then point
`--theme-file` at that file.

## The theme library (MCP only)

The MCP server keeps user themes as `.dstheme` files in
`~/Library/Application Support/deckperfect/Themes` (`DECKPERFECT_THEMES_DIR`
moves it). Its tools `create_theme`, `customize_theme`, `rename_theme` and
`remove_theme` manage them, and inside the server a deck's `theme:` may name a
library theme.

The plain command line never reads the library: a deck with `theme: My Theme`
is drawn with `plain` by `deckperfect talk.md`. Use
`--theme-file "$HOME/Library/Application Support/deckperfect/Themes/<file>.dstheme"`
instead. See [AI assistants (MCP)](07-mcp.md#themes).
