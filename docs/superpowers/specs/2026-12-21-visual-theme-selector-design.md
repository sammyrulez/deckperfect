# Visual theme selector — design

**Date:** 21 December 2026
**Status:** proposed

## Intent

Choosing a theme today means guessing: `-t folio -v 3`, render, open the PDF,
try again. Seven bundled themes with several variants each (and, through MCP, a
user library) make that slow. The user wants to **see their own deck** dressed
in every theme and variant side by side, pick one by eye, and have the choice
**written into the Markdown** as `theme: Name, n`, so that it sticks for every
later render, presentation and export.

Two ways in, same result:

- **CLI**: a native window. The user runs it on a deck, clicks a preview, the
  file is updated.
- **MCP**: the user, inside the client (Claude Desktop, Claude Code), asks the
  assistant to show the themes; the assistant shows a labelled grid image; the
  user says "Folio 3"; the assistant writes it into the file.

The person who chooses is always the human; the MCP side is not meant for an
agent picking a theme on its own.

## Goals

1. `deckperfect talk.md --choose-theme` opens a window with previews of the
   deck in every bundled theme and variant; choosing one rewrites the theme
   directive of `talk.md` and closes the window.
2. Two new MCP tools: `preview_themes` returns a labelled grid image of the
   open document in the available themes and variants; `set_document_theme`
   writes `theme: Name, n` into the document's Markdown file.
3. The previews use the user's own slides, not a canned sample.
4. Writing the directive changes only the theme directive: every other byte of
   the file stays as it was.
5. The label shown on a preview ("Folio 3") is exactly what gets written
   (`theme: Folio, 3`) and what `-t folio -v 3` would render.

## Non-goals

- **Interactive UI inside the MCP client** (MCP Apps, `ui://` resources). It
  can be added later on top of `preview_themes`; client support is uneven
  today.
- **An HTML page or a local web server.** Rejected (see Approaches).
- **Editing themes from the picker.** `customize_theme` and `create_theme`
  already exist; the picker only chooses.
- **Changing the CLI theme precedence or making the CLI read the user
  library.** Decision 5 of the MCP spec stays.

## Anti-goals

- A rewrite that reformats, reorders or re-encodes the Markdown, touches a
  `theme:` inside a code block or a slide, or leaves two competing theme
  directives behind.
- Overwriting a file that changed on disk since the previews were made.
- Previews that differ from what the real render produces: they must go through
  the same layout and drawing code (`SlideRasterizer`).

## Constraints

- Swift, macOS 13+, no third-party dependency (project rule).
- AppKit for the window, as `--present` already does: a single executable, no
  `.app`, the process becomes a GUI app for the duration and needs a graphical
  session.
- The WebKit engines (Mermaid, Observable Plot) need the main run loop: all
  rendering happens on the main thread, in the window as in the MCP server.
- MCP stdout carries protocol messages only.
- This is a deliberate exception to the MCP spec's non-goal "Editing the
  Markdown of a deck": `set_document_theme` is the one tool that writes the
  source, and it says so in its description. Update the MCP spec's non-goal
  line to point here.

## Approaches

Shared by all three: a preview renderer (slides of the deck × theme × variant,
through `SlideRasterizer`) and a directive writer. What differs is how the
previews reach the user.

- **A. Native window for the CLI + grid image over MCP** — *chosen by the
  user.* Reuses the AppKit set-up of the projector mode and the image content
  blocks the MCP server already returns (`includeImage`). Works with every MCP
  client. Over MCP the user answers in words instead of clicking.
- **B. As A, plus an interactive MCP App (`ui://` HTML) for the client.**
  Clickable in the client, but only some clients render it, it brings HTML/JS
  and resource handling the server does not have, and two UIs to maintain.
  Left as a possible follow-up.
- **C. A local HTML page for both, with a tiny HTTP server writing back.** Not
  a native window and adds an HTTP server. Rejected.

## Design

### Sample slides

The previews show up to **three slides of the deck**, chosen by default as:

1. the first slide;
2. the first later slide with body content (paragraphs, lists, quote, table),
   not only headers;
3. the first later slide with code, an image, a diagram or a chart;

skipping any that does not exist and never repeating one. A deck with one
slide shows one. Both the CLI (`--preview-slides 2,5,7`) and the MCP tool
(`slideNumbers`) let the user override the choice, with the same 1-based
`slideNumber` convention as `render_slide`. Previews show the last build step,
as the PDF does.

### Preview renderer (library)

New folder `Sources/DeckPerfect/ThemePicker/`.

- `ThemeSampleSlides` — the selection above, a pure function over `SlideDeck`.
- `ThemePreviewRenderer` — given a parsed deck, a `ThemeDocument`, a variant
  index, a slide index and a pixel width, returns a `CGImage`. It builds the
  `StylesheetResolver` from the theme and variant directly, so the deck's own
  `theme:` directive does not override the preview. The aspect ratio is the
  deck's. Results are cached by (theme, variant, slide, width). Warnings
  (missing fonts, overflow) are collected per theme/variant, not printed per
  cell.
- `ThemeContactSheet` — composes cells into one image with labels drawn under
  each cell ("Folio 3"), the current theme of the deck outlined, and returns
  PNG data plus the list of cells with their position, label, theme ID and
  variant number.

### Directive writer (library)

`ThemeDirectiveWriter.rewrite(source: String, themeName: String, variant: Int)
-> (source: String, location: Location)`, pure, heavily unit-tested.

The deck's effective theme comes from the leading metadata, where a plain
`key: value` command beats the YAML frontmatter and, among several, the last
one applied wins (`DeckParser.apply`). The writer edits **the line that is
effective today**:

- a plain `theme:` command in the leading metadata → that line is replaced;
- otherwise a `theme:` key in the frontmatter → that line is replaced, keeping
  its indentation and YAML quoting style;
- otherwise, if there is a frontmatter block → a `theme:` line is added at the
  end of it;
- otherwise → `theme: Name, n` is inserted as the first line of the file.

Other `theme:` lines in the leading metadata that would now be shadowed or
conflict are removed, so that one directive remains. Nothing outside the
leading metadata is ever touched (a `theme:` in a code block or slide text
stays). Line endings (LF/CRLF), the final newline and the encoding are kept.
The variant is always written, `, 1` included. The name written is the theme's
display `name` (`Folio`, `Zodiak`), which the parser reads case-insensitively;
for a library theme it is the name the MCP server resolves.

A library theme's name may not survive the round trip: `DeckParser` splits
`theme:` on every comma (`Talk, dark` reads back as `Talk`), and
`ThemeLibrary.resolve(directive:)` ignores case and spaces, so `Fo lio` would
resolve to the bundled Folio and `My Talk`/`MyTalk` are indistinguishable.
When the display name does not resolve back to the same theme, the writer
uses the theme's `identifier` instead, which always resolves. To keep goal 5,
the label of every cell is computed from what would be written (so such a
theme shows as `talk-dark 2`, not `Talk, dark 2`). Nothing changes in
`create_theme`/`rename_theme`. *(Builder-check finding, settled as my call.)*

The leading metadata can contain HTML comments, which `DeckParser` strips
before parsing: the writer works on the original text and must map lines
itself rather than reuse the parser's line numbers.

The rewrite is then checked by parsing the result with `DeckParser` and
asserting the deck now resolves to the chosen theme and variant; if not, the
file is not written and an error explains why.

Writing is atomic (temporary sibling, then replace), guarded by a revision:
the SHA-256 of the bytes the previews were made from (CLI) or the
`expectedDocumentRevision` (MCP). A mismatch refuses to write.

### CLI: `--choose-theme`

`deckperfect talk.md --choose-theme [--preview-slides 2,5,7] [-a 4:3]
[--engines dir] [--substitute-font …] [--no-open-fonts]`. Any other option
alongside is an error (exit 2), like `--mcp`. Bundled themes only: the CLI does
not read the user library.

The window (AppKit, same set-up pattern as `PresenterApp`, ordinary window, not
full screen):

```
┌──────────────────────────────────────────────────────────────────────┐
│ talk.md — choose a theme                      current: Plain 1       │
├──────────────────────────────────┬───────────────────────────────────┤
│ Plain   [▢1] [▢2] [▢3]           │  Folio 3                          │
│ Dark    [▢1] [▢2] [▢3]           │  ┌─────────────────────────────┐  │
│ Ink     [▢1] [▢2] [▢3]           │  │      sample slide 1         │  │
│ Zodiak  [▢1] [▢2] [▢3] [▢4]      │  └─────────────────────────────┘  │
│ Folio   [▢1] [▢2] [■3] [▢4]      │  ┌────────────┐ ┌────────────┐   │
│ Signal  [▢1] [▢2] [▢3] [▢4]      │  │  slide 2   │ │  slide 3   │   │
│ Rally   [▢1] [▢2] [▢3] [▢4]      │  └────────────┘ └────────────┘   │
│                                  │  warnings: 1 font not installed   │
├──────────────────────────────────┴───────────────────────────────────┤
│                                     [Cancel]   [Use Folio 3]         │
└──────────────────────────────────────────────────────────────────────┘
```

- Left: one row per theme, one thumbnail per variant (the first sample slide).
  Right: the selected theme/variant on all sample slides, large, with its
  warnings.
- Click selects; double-click, Return or the button writes the file and quits;
  arrow keys move the selection; Esc or Cancel quits without writing. The
  current theme of the deck is preselected and outlined.
- Thumbnails fill in progressively on the main run loop, so the window appears
  at once even with slow diagrams.
- On success it prints `theme: Folio, 3 → talk.md` on stdout and exits 0; on
  cancel it prints nothing and exits 0; on a write failure (revision changed,
  verification failed, I/O) it reports on stderr and exits 1, leaving the file
  untouched.

### MCP: `preview_themes`

Input: `documentID` (required), `themeIDs` (optional list, default all bundled
themes plus the user library), `slideNumbers` (optional, overrides the sample
slides), `cellPixelWidth` (default 320, max 640), `outputPath` (optional: also
save the PNG there, same rules as the render tools for parents and
`overwrite`).

Two shapes, chosen by how many themes are asked for:

- **Overview** (several themes): rows are themes, columns are variants, each
  cell shows the first sample slide. One image, readable at a glance.
- **Close-up** (a single theme in `themeIDs`): rows are its variants, columns
  are the sample slides.

Output: the PNG as an image content block (always), and structured content
with `documentRevision`, the sample slide numbers, the current theme of the
document, and the cells (`label`, `themeID`, `variantID`, `row`, `column`,
`warnings`). If the image would exceed 4096 px on a side, the server pages it
(`offset`/`nextOffset` over themes) rather than shrinking cells to
illegibility. The description tells the assistant to show the image to the
user and let the user choose, then call `set_document_theme` with the
`documentRevision` it received.

### MCP: `set_document_theme`

Input: `documentID`, `themeID`, `variantID` (required, 1-based or name, as in
`apply_theme`), `expectedDocumentRevision` (optional but recommended).

Writes through `ThemeDirectiveWriter`, reloads the document, clears any
session `apply_theme` for it (the directive now decides), and returns the new
`documentRevision`, the line written and where (plain command / frontmatter /
inserted), and — for a library theme — a warning that the CLI without `--mcp`
does not read the library and will render Plain. Marked `readOnly: false`,
`destructive: false`, `idempotent: true`.

## Decisions made for the user (check these)

1. Up to three sample slides, chosen by the rule above, overridable.
2. CLI picker shows bundled themes only; MCP shows bundled + library.
3. Window: theme × variant grid on the left, large preview of the selection on
   the right; double-click/Return writes; cancel exits 0.
4. The writer edits the effective directive and removes competing ones in the
   leading metadata; it inserts in the frontmatter when there is one, else on
   line 1.
5. The variant is always written, even `, 1`.
6. `preview_themes` always returns the image inline; the file on disk is
   optional.
7. Flag names: `--choose-theme`, `--preview-slides`; tool names
   `preview_themes`, `set_document_theme`.
8. A library theme whose name would not read back (commas, clash after
   ignoring case and spaces) is written by its `identifier`, and its label shows
   that.

## Left to the builder

- Cell sizes, spacing, label typography, colours of the outline, window
  default size.
- Cache eviction in the window (bitmaps at thumbnail size are small).
- Exact error codes of the new tools, following `MCPTools`' existing ones.
- How the contact sheet draws labels (CoreText, as the engine does).

## Testing

- `ThemeDirectiveWriter`: unit tests for every case above — plain command,
  frontmatter (quoted and unquoted), both, several `theme:` lines, none, CRLF,
  no final newline, `theme:` in code and slides untouched, verification by
  re-parsing.
- `ThemeSampleSlides`: decks with one slide, headers only, no code, overrides
  out of range.
- `ThemeContactSheet`: cell layout and labels, image size, paging.
- MCP: `preview_themes` and `set_document_theme` through the in-memory
  transport, including revision mismatch and library-theme warning.
- The window: manual check (it needs a graphical session), plus a test of the
  option parsing for `--choose-theme`.
- README and AUTHORING gain a short section; the embedded documentation
  follows automatically.
