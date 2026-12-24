---
name: deckperfect
description: Use when writing, editing, reviewing or rendering a Markdown presentation with deckperfect — a .md deck with slides separated by ---, deckperfect directives such as [.column], [.autoscale], [.code-highlight] or theme:, or a request to turn content into slides, a talk or a PDF deck. Covers the deckperfect Markdown dialect, themes, and the deckperfect MCP server for checking and rendering slides.
---

# Writing presentations with deckperfect

deckperfect renders one Markdown file into a PDF deck (or presents it on screen).
Its Markdown is **not CommonMark**: a few rules differ, and the layout reacts to
what is on a slide. Write the deck, then check it — with the MCP server when it is
connected, with the CLI otherwise.

The full syntax reference is `AUTHORING.md` (also available through the MCP tool
`search_documentation`). This skill is the working subset plus the workflow.

## Workflow

1. **Plan the story first**: one idea per slide, a title slide, section breaks,
   a closing slide. Aim for 3–6 short lines of body per slide.
2. **Write the deck** as a single `.md` file (directives at the top, slides
   separated by `---`). Images and datasets go next to it, with relative paths.
3. **Check it** (see *Checking with MCP* below): no warnings, every slide fits.
4. **Look at it**: render the slides that matter to PNG and look at them before
   saying the deck is done.
5. **Choose a theme** with the user if they have not named one.
6. **Render** the PDF: `deckperfect talk.md` → `talk.pdf`.

Never claim a deck is finished without step 3. A deck that overflows renders
anyway, so only the check reveals it.

## The document

```markdown
---
title: Quarterly results
theme: Folio, 3
autoscale: true
slidenumbers: true
footer: Quarterly review · December 2026
---

# [fit] Quarterly results

---

# Where we stand

- Revenue up 12%
- Two new markets
  - Spain
  - Portugal

^ Presenter note: mention the currency effect.
```

- The preamble is either plain `key: value` lines at the top, or a YAML block
  between `---` lines at the very start (Obsidian style). Unknown keys are skipped
  with a warning. In YAML, quote hex colours (`'#F7F4ED'`) and values containing
  `: `.
- After the preamble, a line of `---` separates slides.
- Useful document directives: `theme`, `title`, `language`, `aspect-ratio`
  (`16:9` or `4:3`), `autoscale`, `slidenumbers`, `slide-count`, `footer`,
  `build-lists`, `slide-transition`, `fit-header: #, ##`,
  `slide-dividers: #` (headers start slides, no `---` needed).
- A slide directive `[.key: value]` on its own line overrides the document one on
  that slide: `[.autoscale: true]`, `[.hide-footer]`, `[.background-color: #101010]`,
  `[.header: #d81159]`, `[.slide-transition: push(vertical, 0.4)]`.
  `[.hide-footer:]`, `[.header-vertical-alignment:]`, `[.table-separator:]` and
  `[.code-highlight:]` work **only** on a slide, never in the preamble.

## Dialect rules that bite

| Rule | Consequence |
|---|---|
| Lines of a paragraph are **not joined** | A line break in the source is a line break on the slide. Write each paragraph on one line unless you want the break. |
| Lists nest by **two** spaces | `  - child`, not four spaces. |
| `_` is an emphasis delimiter | `does_not_exist` becomes italic. Put identifiers in backticks. |
| No space after an opening delimiter | `* x *` stays literal; write `*x*`. |
| Quote author goes **outside** the quote | `> text` then a line `-- Author`. Any `--` line after a quote becomes the author. |
| `<br>` for breaks in headers and footers | A real newline would end them. |
| Blank lines add no space | Spacing is optical and automatic; don't stack empty lines. |
| Remote images are not downloaded | Use local files only. |
| `^ text` is a presenter note | It never shows on the slide. |
| `<!-- … -->` is hidden | Comments never reach the output. |

## Slide building blocks

**Titles.** `# [fit] Big title` fills the width. A slide with only headers is
set larger and centred vertically — use it for title and section slides.

**Images** (path relative to the deck):

```markdown
![](photo.jpg)                 background, filling the slide (filtered under text)
![left](photo.jpg)             split: image left, content right
![right, fit](diagram.png)     split, image shown whole
![inline, 60%](logo.svg)       in the text flow
![original](photo.jpg)         no theme filter
```

Several `![](…)` on consecutive lines of one paragraph become columns. Modifiers
go in the alt text: `fit`, `fill`, `60%`, `filtered`, `original`, `bw`, `vivid`,
`noir`, `corner-radius(24)`, `alpha(0.6)`, `blur(0.3)`, `alt(A description)`.
Leftover words become the alternative text — always give one.

**Columns:**

```markdown
# Before and after

[.column]
## Before
- slow

[.column]
## After
- fast
```

**Quotes:**

```markdown
> Simplicity is the ultimate sophistication.

-- Leonardo da Vinci
```

**Code** — highlighted by language, with optional frame, title and stepwise
highlighting (each `[.code-highlight:]` is one build step under `--present`; the
PDF shows the last):

````markdown
[.code-background: window(github-dark)]
[.code-highlight: 1]
[.code-highlight: 2-3]
```swift, [.title: Answer.swift], [.line-numbers: true]
let answer = 42
print(answer)
```
````

**Formulas:** `$$E = mc^2$$` inline, or `$$` on lines of their own for a block.

**Diagrams:** a ` ```mermaid ` fence; colours follow the theme, `[.graph: excalidraw]`
gives the hand-drawn look.

**Charts:** a ` ```plot ` fence holding an Observable Plot spec in **JSON** (not
JavaScript): top-level `data` or `dataFile` (CSV/JSON next to the deck), `marks`
as a list of `{"type": "barY", "options": {…}}`. Add
`[.description: "…"]` on the fence to say what the chart shows.

**QR codes:** a ` ```qr ` fence with an ASCII URL; put a readable link next to it.

**Tables:** a header row and a `|:---|:---:|---:|` delimiter row (colons align).

**Footnotes:** `claim[^1]` and `[^1]: source` anywhere on the slide.

**Links between slides:** `<a name="details"/>` on the target slide,
`[see details](#details)` elsewhere.

**Presenting extras:** `build-lists: true` reveals list items one by one;
`slide-transition: fade(0.5)` (also `push`, `reveal`, `zoom`, `cube`, `doorway`,
`crossZoom`, `dots`, `fadeThroughColor`). Both affect only `--present`.

## Themes

| Theme | Character | Variants |
|---|---|---|
| `plain` | Helvetica Neue, neutral | light, warm |
| `dark` | Helvetica Neue on dark grounds | midnight, forest |
| `ink` | Georgia on paper | paper |
| `zodiak` | Zodiak display serif + DM Sans, centred titles | nocturne, vellum, eclipse, rose |
| `folio` | Newsreader, book-like, small-caps sub-heads | ivory, sage, library, harbour |
| `signal` | Space Grotesk + IBM Plex, technical, top-anchored | terminal, beacon, hazard, radar |
| `rally` | League Gothic poster capitals, saturated | varsity, flare, pitch, chalk |

Write `theme: Name, n` (variant counted from 1). If the user has not chosen, show
them with `preview_themes` rather than picking for them.

## Layout: how to make slides fit

- The style of a slide comes from **what is on it** (headers only, quote only,
  split image, footer…). To change how a slide looks, change its content.
- Content that does not fit **overflows** with a warning. Fix it by cutting text
  or splitting the slide first; `[.autoscale: true]` (or `autoscale: true` for the
  deck) shrinks the slide to fit, as a last resort for dense slides.
- A slide with a single block, only headers or only a quote is centred
  vertically on its own.

## Checking with MCP

When the `deckperfect` MCP server is connected (tools such as `open_document`,
`inspect_slides`), use it — it gives slide-level answers the CLI does not. If it
is not connected, the user can add it with:

```bash
claude mcp add deckperfect -- deckperfect --mcp
```

The loop:

1. `open_document` with `path` (absolute) → keep the `documentID`. The file is
   re-read when it changes, so edit the Markdown with your normal file tools and
   call the inspection tools again; no need to reopen.
2. `inspect_slides` → titles, build steps, notes and **warnings** per slide, plus
   document warnings (unknown directives, missing engines). Pages of 20: follow
   `nextSlideNumber`.
3. `inspect_slide_layout` (with `includeNodes: false` for a quick pass) →
   `contentFits`, `wasShrunkToFit`, overflow in points. Fix every slide that does
   not fit.
4. `render_slide` with `slideNumber`, `pixelWidth` (1280 is plenty),
   `outputDirectory` and `includeImage: true` → look at the slide. Use
   `buildStepIndex` to see an intermediate build step. Do this at least for the
   title slide and for every slide with images, columns, code, charts or diagrams.
5. `read_slide_source` → the Markdown of a slide with its line range, to edit the
   right lines of a long deck.
6. `render_markdown` → try a single slide (`markdown`, `pixelWidth`,
   `outputDirectory`, optional `theme: {identifier, variant}`) without touching
   the file — handy to compare two layouts. Relative images need
   `assetBaseDirectory`.

Themes through MCP:

- `preview_themes` → one labelled PNG grid of the deck's own slides in every
  theme and variant (`themeIDs` to narrow it). Show it and let the user choose.
- `set_document_theme` with `themeID`, `variantID` and the
  `expectedDocumentRevision` returned by the preview → writes `theme: Name, n`
  into the Markdown. It is the only MCP tool that edits the source.
- `apply_theme` → tries a theme for this session only, without touching the
  file (a `theme:` in the Markdown still wins).
- `list_themes`, `inspect_theme`, `create_theme`, `customize_theme` → for a custom
  theme in the user library.

Output and presenting:

- `export_presentation` with `format: "pdf"` and `outputPath` (a file) → the
  final PDF; `format: "png"` with `pixelWidth` and `outputPath` (a directory) →
  one PNG per slide, `builds: "all"` to include every build step. Existing output
  is replaced only with `overwrite: true`.
- `start_presentation`, `navigate_presentation` (`next`, `previous`,
  `next_slide`, `go_to_slide` with `slideNumber`, …), `stop_presentation` → the
  full-screen projector mode, when the user wants to rehearse.

Reference questions: `search_documentation` with a `query`, then
`read_documentation` with the `topicID` — faster than guessing a directive.

Fonts: `list_font_substitutes` says which theme fonts are missing; the fix is
`deckperfect-fetch-fonts --install` (Homebrew) or
`Scripts/fetch-open-fonts.sh --install` (source checkout), run by the user.

## Checking without MCP

```bash
deckperfect talk.md --strict          # exit 1 on any warning; read stderr
deckperfect talk.md --debug-frames    # draws every node's frame
deckperfect --fonts                   # fonts needed vs installed
```

| Warning | Fix |
|---|---|
| `the content overflows by N pt` | cut, split the slide, or `[.autoscale: true]` |
| `font not installed X → Y` | install the free fonts (see above) |
| `images not found: …` | wrong path; paths are relative to the deck |
| `unknown document directive: «x»` | typo in the preamble |
| `internal link with no destination` | add the matching `<a name="x"/>` |
| `engine not available — «…» is missing` | the JavaScript engines are not installed: formulas, Mermaid and charts fall back to source text |

To look at a slide without MCP, render the PDF and open it, or convert a page with
`sips -s format png talk.pdf --out talk.png` (first page only).

## Done means

- `inspect_slides` (or `--strict`) reports no warnings.
- `inspect_slide_layout` reports every slide fits, or the user accepted autoscale.
- You have looked at rendered slides, not only read the Markdown.
- The theme is the user's choice, written in the deck.
