# DecKPerfect

Renders a Markdown presentation as a PDF, with an engine written from scratch in
Swift: its own Markdown parser, a stylesheet cascade of contextual groups, layout
with optical baseline→cap-height spacing, autoscale by bisection, CoreGraphics
output.

Website, with the full documentation: **[blog.r6i.it/deckperfect](http://blog.r6i.it/deckperfect/)**.

How to use it, from the first install to CI: **[the user guide](docs/guide/README.md)**.

How to write a deck, syntax by syntax: **[AUTHORING.md](AUTHORING.md)**.

## Installation

With Homebrew (macOS 13+, Apple silicon and Intel):

```bash
brew tap sammyrulez/tap
brew trust sammyrulez/tap           # once: Homebrew loads third-party taps only once trusted
brew install deckperfect
```

From source, with the Swift toolchain: `swift build -c release`. Details, the
theme fonts and the JavaScript engines: [Getting started](docs/guide/01-getting-started.md).

## Usage

```bash
deckperfect talk.md                    # → talk.pdf
deckperfect talk.md --strict           # fail on any warning
deckperfect talk.md --present          # present on screen
deckperfect talk.md --choose-theme     # pick a theme by eye
deckperfect --mcp                      # serve AI assistants over MCP
```

`deckperfect --help` lists every option. The [user guide](docs/guide/README.md)
covers them all:

| | |
|---|---|
| [Getting started](docs/guide/01-getting-started.md) | install, a first deck, render, present |
| [The command line](docs/guide/02-command-line.md) | modes, options, output, exit codes, environment |
| [Themes](docs/guide/03-themes.md) | bundled themes and variants, choosing one, theme files |
| [Presenting](docs/guide/04-presenting.md) | displays, keys, build steps, transitions |
| [Exporting and sharing](docs/guide/05-exporting-and-sharing.md) | PDF, notes pages, TextBundle |
| [Fonts and engines](docs/guide/06-fonts-and-engines.md) | free font catalogue, formulas, highlighting, diagrams, charts |
| [AI assistants (MCP)](docs/guide/07-mcp.md) | setup and tools of `deckperfect --mcp` |
| [Recipes](docs/guide/08-recipes.md) | Makefile, CI, batch renders, handouts |
| [Troubleshooting](docs/guide/09-troubleshooting.md) | every warning and error |

## Architecture

```
Markdown ──► [Block] ──► Slide (groups) ──► Stylesheet ──► [SlideNode] ──► PDF
            parser        model            cascade        typesetting    CoreGraphics
```

| Module | Role |
|---|---|
| `Markdown/` | `InlineParser`, `BlockParser`, `DeckParser` — a linear Sundown-style scan, not CommonMark |
| `Model/` | `Slide`, `SlideAttributes`, `ContentGroup` |
| `Options/` | `CommandParser` and the two directive surfaces |
| `Theme/` | `ThemeLoader` (permissive JSON), `StylesheetResolver` (the cascade), bundled themes |
| `Text/` | `FontResolver`, `OpenFontCatalog`, `AttributedBuilder`, `TextBlock` (CoreText metrics), `CodeHighlighter` |
| `Layout/` | `LayoutDescriptors` (spacing rules), `NodeBuilder`, `SlideLayout` (solver + autoscale) |
| `Render/` | `PDFRenderer`, `ImageLoader`, `ImageFilters` (the theme filters) |
| `MCP/` | `MCPServer` (JSON-RPC over stdio), the tools, `ThemeLibrary`, the embedded documentation |

### The three mechanisms that matter

**The cascade.** Six booleans about the composition of the slide — `onlyHeaders`,
`onlyQuote`, `hasLeftImage`, `hasRightImage`, `hasFooter`, `is4by3` — select the
eight stylesheet groups, from the most generic (`base`) to the most specific
(`split.only-header`). The groups are partial: they declare only the deltas. The
result is memoised per combination of attributes.

**Optical spacing.** The distance between two blocks is measured from the *baseline*
of the last line of the first to the *cap-height* of the first line of the second,
not between the boxes. The rules live in `BaseSpacing.rules` as pairs of node kinds
with a multiplier of the font size. It is the reason why changing the font of a
theme does not break the vertical rhythm.

**Autoscale.** A binary search on the total height: `hi` starts at the natural
height, `lo` at zero, at every step `mid = (hi − lo)·0.5 + lo` is tried, **the
whole** layout pass is re-run at scale `mid / natural`, and the interval narrows
according to the sign of the overflow. Factor `0.5`, tolerance `1 pt`.

## Tests

```bash
swift run deckperfect-tests
```

213 tests over parsing, cascade, layout, render, fonts, filters, build steps,
transitions, projector mode and the MCP server. The environment only has the Command Line Tools,
where neither XCTest nor swift-testing is available: the tests are an executable
with a minimal harness (`Sources/DeckPerfectTests/Harness.swift`).

## Examples

`Examples/showcase.pdf` is the demonstration PDF, already rendered: 15 slides that
exercise the whole engine — cascade, optical spacing, autoscale, split images,
filters, columns, tables, per-line code highlighting, notes.

`Examples/filters.pdf` shows the filters one by one: the theme duotone, `original`,
the five presets and the composable controls.

```bash
swift run deckperfect Examples/showcase.md -o Examples/showcase.pdf
swift run deckperfect Examples/filters.md  -o Examples/filters.pdf
swift run deckperfect Examples/showcase.md -t ink -a 4:3 -o /tmp/showcase-43.pdf
swift run deckperfect Examples/demo.md  -o /tmp/demo.pdf
swift run deckperfect Examples/media.md -o /tmp/media.pdf
swift run deckperfect Examples/qr-codes.md -o /tmp/qr-codes.pdf
```

## Licence

MIT — see [LICENSE](LICENSE). The bundled JavaScript engines and the fonts keep
their own licences.
