# deckperfect

Renders a Markdown presentation as a PDF, with an engine written from scratch in
Swift: its own Markdown parser, a stylesheet cascade of contextual groups, layout
with optical baseline→cap-height spacing, autoscale by bisection, CoreGraphics
output.

Website, with the full documentation: **[deckperfect.r6i.it](https://deckperfect.r6i.it/)**.

How to write a deck, syntax by syntax: **[AUTHORING.md](AUTHORING.md)**.

## Installation

With Homebrew (macOS 13+, Apple silicon and Intel):

```bash
brew tap sammyrulez/tap             # once
brew trust sammyrulez/tap           # once: Homebrew loads third-party taps only once trusted
brew install deckperfect
deckperfect-fetch-fonts --install   # optional: the free fonts the themes ask for
```

Once the tap is trusted, `brew install sammyrulez/tap/deckperfect` also works
in one command. `brew upgrade deckperfect` brings in new releases.

The formula ships the JavaScript engines too: formulas, code highlighting and
diagrams work straight away.

### From source

```bash
swift build -c release
cp .build/release/deckperfect /usr/local/bin/
```

Requires macOS 13+ and the Swift toolchain (the Command Line Tools are enough).
No external dependency: the render never opens the network.

Formulas, code highlighting and diagrams do need JavaScript bundles that are not
in the repository. They are downloaded once:

```bash
Scripts/fetch-engines.sh ~/deckperfect-engines
export DECKPERFECT_ENGINES=~/deckperfect-engines
```

Without them the render still works, with the fallback output described below.

## Usage

```bash
deckperfect talk.md                        # → talk.pdf
deckperfect talk.md -o build/talk.pdf -t dark -v 2
deckperfect talk.md --autoscale --notes
deckperfect talk.md --theme-file Mine.dptheme
deckperfect talk.md --present              # present on screen instead of writing the PDF
deckperfect talk.md --watch                # write the PDF again on every save
deckperfect talk.md --present --watch      # the projector follows the saves
deckperfect talk.md --textbundle talk.textbundle   # pack the deck with its assets
```

The input can also be a `.textbundle`: its `text.md` is rendered, with its assets.

| Option | Effect |
|---|---|
| `-o, --output <file>` | Destination PDF (default: the input with a `.pdf` extension) |
| `-t, --theme <name>` | Bundled theme: `plain`, `dark`, `ink`, `zodiak`, `folio`, `signal`, `rally` (case does not matter; an unknown name is an error) |
| `--theme-file <file>` | External theme: a `.dptheme` [theme package](#theme-packages) |
| `-v, --variant <n>` | Colour variant, 1-based |
| `-a, --aspect <16:9\|4:3>` | Force the aspect ratio |
| `--notes` | A presenter notes page after every slide |
| `--autoscale` | Turn autoscale on for every slide |
| `--substitute-font <from=to>` | Substitute an unavailable font (repeatable) |
| `--no-open-fonts` | Turn off the catalogue of free substitutes |
| `--engines <dir>` | Directory of the JavaScript engines; `none` turns them off |
| `--fonts` | List the font catalogue and what is installed |
| `--debug-frames` | Draw the frames of the nodes |
| `--strict` | Exit with code 1 when there are warnings |
| `--watch` | Keep running and redo the work on every save ([below](#watch-mode)) |
| `--present` | Present on screen instead of writing the PDF ([below](#projector-mode)) |
| `--projector-display <n>` | With `--present`: the projection display, numbered from 1 as in the menu |
| `--notes-display <n>` | With `--present`: the presenter display, with notes and clock |
| `--transition <name>` | With `--present`: the transition for the slides that declare none |
| `--textbundle <out.textbundle>` | Write a TextBundle instead of the PDF ([below](#textbundle)) |
| `--choose-theme` | Choose a theme by eye in a window and write it into the deck ([below](#choosing-a-theme)) |
| `--theme-from-pptx <file>` | Write a theme with the look of a PowerPoint file ([below](#theme-from-a-powerpoint-file)) |
| `--preview-slides <n,n,n>` | With `--choose-theme`: the slides to preview |
| `--mcp` | Run as an MCP server on stdin/stdout, for AI assistants ([below](#mcp-server)) |

Warnings (overflowing content, missing fonts, images not found, engines absent,
charts that cannot be drawn) go to `stderr`; `DECKPERFECT_DEBUG=1` adds the layout
trace.

### Choosing a theme

```bash
deckperfect talk.md --choose-theme
deckperfect talk.md --choose-theme --preview-slides 1,4,9
```

Opens a window with the deck in every bundled theme and variant: one row per
theme, one thumbnail per variant, and on the right the selection large on up to
three slides of the deck — by default the first, one with body text and one with
code or images. Click to select, arrows to move, double-click or Return to choose,
Esc, ⌘W or ⌘Q to leave without changes. The current theme is preselected.

Choosing writes `theme: Name, n` into the Markdown and prints the line. Only the
theme directive changes: the one in effect is replaced, whether a plain command
or a key of the YAML frontmatter — keeping the key as spelled, the YAML quotes and
a trailing `# comment` — others that would contradict it are removed,
and when there is none the line is added — inside the frontmatter if there is
one, at the top otherwise. Nothing is written if the file changed while the
window was open (exit code 1). Beside `--choose-theme` only `--preview-slides`,
`-a`, `--engines`, `--substitute-font` and `--no-open-fonts` are accepted. Like
`--present`, it needs a graphical session.

### Theme from a PowerPoint file

```bash
deckperfect --theme-from-pptx Template.pptx                 # → Template.dptheme
deckperfect --theme-from-pptx Template.potx -o Company.dptheme --name "Company"
deckperfect talk.md --theme-file Company.dptheme -v 2
```

Reads a PowerPoint presentation or template (`.pptx`, `.potx`) and writes a
[theme package](#theme-packages) with its look: the colour scheme, the heading and body
fonts, the title and body sizes of the slide master (the list style of its title
and body placeholders wins over the master's text styles, as in PowerPoint), bold,
alignment, capitals and line spacing of the title, the master's background — a
colour, a gradient or a picture — and the content margins of the title and body placeholders. Sizes are scaled from
the PowerPoint slide to deckperfect's reference size (1280 pt wide for 16:9, 1024
for 4:3); the other roles keep the proportions of `plain`, on which the theme is
built.

The theme has three variants: `master`, the slide master's own palette; `dark` —
or `light` when the master is dark — on the most saturated of `dk1`/`dk2`; and
`accent`, on `accent1`. Accents too faint on a background are pushed towards the
text colour until they read.

A **gradient** background becomes the `master` variant's `backgroundGradient`
(a radial one is drawn as linear, top to bottom). A **picture** background goes
inside the package, as `images/background.png`; the picture is recoloured as
PowerPoint shows it (`duotone`, transparency over the background colour). The
heading and body fonts go in too when they are installed and are not macOS's own,
so the one `.dptheme` file is all another Mac needs.

What a theme cannot hold is reported on `stderr` and left out: the master's
pictures and logos, patterns (their background colour is used), pictures in a
format deckperfect cannot draw (EMF, WMF), and fonts that are not installed (the
usual [font substitution](#fonts) applies). The MCP tool `import_pptx_theme` does
the same into the theme library.

#### Theme packages

A `.dptheme` file is a ZIP archive:

```
Company.dptheme
├── theme.json        the theme: identifier, name, stylesheet, variants
├── images/           the background pictures its variants use
│   └── background.png
└── fonts/            the fonts its styles name that macOS does not ship
    ├── Brand-Regular.otf
    └── Brand-Bold.otf
```

Paths in `theme.json` are relative to the root of the archive
(`"backgroundImage": "images/background.png"`). When a theme is loaded its files
are unpacked to a cache folder and its fonts registered for the process alone —
nothing is installed; a font the Mac already has is used as installed. A font
named by a PostScript name brings its whole family, since a style's weight can
pick a sibling face; fonts in `/System` (macOS's own and the ones it downloads on
demand) are never packed. Mind the licence of the fonts you pack before sharing
a theme.

`--theme-from-pptx` and the MCP theme tools (`create_theme`, `customize_theme`,
`rename_theme`, `import_pptx_theme`) write packages. To make one by hand, zip
`theme.json` with its `images/` and `fonts/` folders and rename the archive to
`.dptheme`.

#### Theme backgrounds

Any theme can give a variant a gradient or a picture, beside its
`backgroundColor`, in the variant's `base`:

```json
"backgroundGradient": { "colors": ["#0E2841", "#156082"], "locations": [0, 1], "angle": 90 },
"backgroundImage": "images/background.png"
```

The angle is in degrees, clockwise from left → right (90 runs top → bottom);
`locations` are optional. The picture fills the slide (aspect fill), is never
filtered, and a relative path is resolved against the root of the theme package.
Drawing order: colour, gradient, picture. A slide with its own picture or its own
`background-color` replaces the theme's background; `backgroundColor` stays what
text legibility and the image filters are judged against, so set it to the
picture's dominant colour.

### Watch mode

```bash
deckperfect talk.md --watch
deckperfect talk.md --present --watch
```

`--watch` keeps the command running and redoes its work every time the deck is
saved, for writing with the result in view.

- **On its own** it writes the PDF, then writes it again on every save of the
  Markdown or of a dataset one of its charts reads, printing the time, the slide
  count and the warnings of each render. A PDF viewer that reloads open files
  (Preview, Skim) follows along. A chart added or removed by an edit is taken into
  account at once. A render that fails is reported and the watch carries on; a
  file removed is waited for. Stop with ⌃C. `--strict` does not apply.
- **With `--present`** every save of the Markdown reads the deck again and the
  projector and the presenter view show the new version at the same slide —
  clamped to the last one if the deck got shorter — with the clock still
  running. The new version is laid out in full before it replaces the old one,
  so no advance has to wait. A deck that cannot be read, or that has no slides,
  leaves the previous version on screen, with a warning on `stderr`.

Editors that save atomically (a new file under the same name) are heard like
the others, and the bursts of events of one save make a single render.

### TextBundle

```bash
deckperfect talk.md --textbundle share/talk.textbundle
```

Writes a [TextBundle](http://textbundle.org) — `text.md`, `info.json` (version 2)
and `assets/` — instead of the PDF, to move or share the deck as one directory.
Local images are copied into `assets/`, the datasets of the charts (`dataFile`)
into `assets/plot-data/`, and their references in the Markdown are rewritten; the
rest of the text is kept byte for byte. A file that does not exist cannot be
copied: its reference stays as it is and a warning says so (`--strict` turns it
into exit code 1). Remote URLs are left alone. The path must end in
`.textbundle`; an existing bundle there is replaced. It cannot be combined with
`--present`.

### Projector mode

```bash
deckperfect talk.md --present
deckperfect talk.md --present --projector-display 2 --notes-display 1
```

Opens the deck on screen without going through the PDF: the same layout and the
same drawing code as the page, so that the projected slide is the printed slide.
It is a single executable, with no `.app`: for as long as the presentation lasts,
the process turns from a terminal tool into an application with windows, and turns
back on exit. It therefore needs a screen and a graphical session: `--present` over
an `ssh` connection, or from any context without a user interface, is not supported.

With **a single display** only the full-screen projection opens. With **two or
more** the projection goes on one and the **presenter view** on the other: current
slide, next slide, a clock counting up (`h:mm:ss`, starting when the windows open)
and the presenter notes. The display is picked with the two flags or, without them,
through a menu on the terminal before any window opens; with no terminal the
default applies (projection on the first non-main display, presenter view on the
main one). At the menu a wrong answer — not a number, an index that does not
exist, or the display already chosen — is refused with the reason and asked again,
up to three attempts per question. In the flags it is instead a hard error: it
exits with code 2 and opens nothing, as for an empty or unreadable deck.

| Key | Effect |
|---|---|
| `→`, space bar | Next step; once the steps are done, next slide |
| `←` | Back, symmetrically |
| `b` | Black screen; a second `b` or an arrow key brings the slide back |
| `esc` | Leave the presentation |

There are two kinds of **build step**, and no others. Lists with `build-lists:
true` (or `[.build-lists: true]` on the slide) appear one item at a time, nested
ones included; the first step shows them all hidden. Code with several consecutive
`[.code-highlight:]` directives is a sequence of steps, one per directive, and the
lines that are not highlighted stay dimmed. The space is reserved from the start:
the items do not move as they appear, and the autoscale does not change from one
step to the next. The PDF does not change: it always shows the last step.

**Transitions** between slides are declared with `slide-transition:` in the
preamble, valid for the whole deck, or with `[.slide-transition: ...]` on a slide,
where it applies to that one only. The declared transition is the one the slide is
*entered* with; going back it is played in reverse, so the return is the exact
inverse of the way out. Nothing animates between the build steps of one slide:
`slide-transition` is the transition between slides, and the one for steps is
another thing, which does not exist here.

```
slide-transition: fade(0.5)
```

| Name | Effect | Arguments |
|---|---|---|
| `fade` | Cross-fade | duration |
| `fadeThroughColor` | Passes through a solid colour, black unless told otherwise | duration, colour |
| `zoom` | The new slide arrives scaled; going back it settles in from the front | duration |
| `push` | The new slide pushes the old one out | duration, direction |
| `reveal` | The old slide slides away and uncovers the new one, still underneath | duration, direction |
| `doorway` | The old slide opens as two doors while the new one approaches, with a reflection below | duration |
| `cube` | The slides rotate as faces of a cube | duration |
| `crossZoom` | A zoom blur combined with a dissolve | duration |
| `dots` | The new slide appears through expanding dots | duration |
| `none`, `false` | No transition (the default) | — |

The arguments go in parentheses, comma-separated, in any order: a number is the
duration in seconds (0.3 without one), a keyword is the direction — `horizontal`,
`vertical`, `leftToRight`, `rightToLeft`, `topToBottom`, `bottomToTop` — and a
colour applies to `fadeThroughColor`. `slide-transition: true` turns on the default
`fade`. Examples: `push(vertical, 0.4)`, `fadeThroughColor(#101010)`.

`doorway`, `cube`, `crossZoom` and `dots` play only when advancing by one slide:
going back, the slide simply changes. Their duration must be greater than zero —
`cube(0)` is reported and plays with the default — and `crossZoom` becomes a
`fade` where the blur filter is not available. Example: `doorway(0.8)`.

Seven other named transitions — `move`, `wipe`, `wipeFromCenter`, `barnDoor`,
`flip`, `iris`, `spotlight` — are read but not implemented: they render as `fade`
and say so on `stderr`. The transition warnings only show up with `--present`: in
the PDF the directive has no effect, and tripping `--strict` with them would mean a
failed render over a line the page does not use.

`--transition` gives a transition to the slides that declare none, without touching
the Markdown: `deckperfect talk.md --present --transition fade(0.4)`. A slide that
declares its own wins. The blackout (`b`) stays instantaneous, and when the bitmap
changes size — projector unplugged, resolution changed — the switch is abrupt:
animating a geometry that is no longer there would only make it worse.

With `--present`, the options `-o`, `--strict`, `--notes` and `--debug-frames` do
not apply and are reported as ignored.
Document, engine and layout warnings go to `stderr` before the first window opens.
The datasets of the charts are watched while the deck is on screen: when one is
edited, replaced, removed or restored, the slides that read it are redrawn (a
removed file shows the chart's diagnostic figure until it comes back), and a line on
`stderr` says what changed. The Markdown itself is reloaded only with
[`--watch`](#watch-mode).
There is no ⌘Q: the way out is `esc` (or ⌃C in the terminal).

### External engines

Formulas and highlighting run in `JavaScriptCore`, Mermaid diagrams and Observable
Plot charts in a headless `WKWebView` — system frameworks, no added dependency and
no network.
The bundles are not in the repository: `deckperfect` looks for them in `--engines`,
in `DECKPERFECT_ENGINES`, in `Engines/` next to the executable, and in the package
root. The expected names:

```
Engines/
  mathjax-svg.js        # MathJax, SVG output
  highlight.js          # highlight.js
  highlight-styles/     # the .css of the themes
  mermaid.js            # Mermaid, browser build
  observable-plot.js    # D3 + Observable Plot, UMD builds concatenated
```

`Scripts/fetch-engines.sh` downloads them from public sources — npm and GitHub — at
pinned versions, and copies the licences next to them (BSD-3-Clause, MIT,
Apache-2.0, ISC); `--list` says what it would take, and from where, without
downloading anything. `observable-plot.js` is the public D3 and Observable Plot,
concatenated.

Without them the render carries on: a formula stays its TeX source, a diagram and a
chart their definition, code falls back to the internal highlighter, and a warning
says which file is missing.

## MCP server

`deckperfect --mcp` turns the executable into a local
[Model Context Protocol](https://modelcontextprotocol.io) server on stdio, so
that an AI assistant — Claude Code, Claude Desktop, Codex, any client of local
stdio MCP servers — can search this documentation, open decks, inspect slides,
builds, warnings and layout, render slides and Markdown to PNG, export PNG and
PDF, manage themes, browse fonts and drive the projector mode. Without the flag
the command line behaves as always.

Register it with Claude Code:

```bash
claude mcp add deckperfect -- deckperfect --mcp
```

or in the JSON configuration of a client (Claude Desktop's
`claude_desktop_config.json`, a project's `.mcp.json`, …):

```json
{
  "mcpServers": {
    "deckperfect": {
      "command": "deckperfect",
      "args": ["--mcp"]
    }
  }
}
```

With a source build, put the absolute path of `.build/release/deckperfect` in
`command`; `"args": ["--mcp", "--engines", "/path/to/Engines"]` points at the
JavaScript engines when they are not next to the executable. Then ask, for
example: *"Use deckperfect to find the documentation for presenter notes"*,
*"Open ~/talks/talk.md and check it for warnings"*, *"Render slide 3 as a PNG"*.

| Tool | What it does |
|---|---|
| `get_app_info` | Version, protocol versions, theme library location, which engines are installed |
| `search_documentation`, `read_documentation` | This README and AUTHORING.md, by section; also the `deckperfect://docs/…` resources |
| `open_document`, `close_document`, `get_document_state` | Open a deck by path (absolute, or relative to the working directory) and get its `documentID`; the file is re-read when it changes |
| `inspect_slides` | Titles, build steps, presenter notes and warnings per slide, plus the document's own warnings |
| `inspect_slide_content` | The parsed tree of one slide: blocks, columns, images, notes, footer, options, what each build step reveals |
| `inspect_slide_layout` | Whether each slide fits, whether autoscale shrank it, the frames of the laid-out nodes |
| `read_slide_source` | The Markdown of each slide with its line range in the file |
| `render_markdown` | One inline Markdown slide to PNG, with optional theme, aspect ratio and asset directory |
| `render_slide` | One slide (any build step) to PNG at a given pixel width |
| `export_presentation` | All or one slide, final frames or every build, as PNG files or a one-slide-per-page PDF |
| `list_themes`, `inspect_theme` | The bundled themes and the user library, with palettes and resolved styles |
| `apply_theme` | The theme of an open document for this session (a `theme:` directive in the Markdown still wins) |
| `preview_themes` | The document's own slides in every theme and variant, as one labelled PNG grid for the user to choose from |
| `set_document_theme` | Write `theme: Name, n` into the document's Markdown — the only tool that edits the source |
| `create_theme`, `customize_theme`, `rename_theme`, `remove_theme` | Clone a theme into the library, change colours, fonts, scales and styles, rename, delete |
| `import_pptx_theme` | Build a library theme from a PowerPoint file (`.pptx`, `.potx`), with what was left out |
| `list_fonts`, `inspect_font` | Installed font faces by exact PostScript name, with traits |
| `list_font_substitutes` | The free-font catalogue and its state on this machine (as `--fonts`) |
| `start_presentation`, `navigate_presentation`, `stop_presentation` | The projector mode, full screen, driven step by step |

Details worth knowing:

- **Output.** Render tools create the output directory (or PDF file) atomically;
  its parent must exist and an existing output is replaced only with
  `overwrite: true`. PNG width is up to 8192 px, the height follows the deck's
  aspect ratio. Relative paths resolve against the server's working directory.
- **Theme library.** User themes are `.dptheme` [packages](#theme-packages) in
  `~/Library/Application Support/deckperfect/Themes` (`DECKPERFECT_THEMES_DIR`
  overrides it). The bundled themes are read-only: `create_theme` clones them.
  Inside the server a deck's `theme:` directive may name a library theme; the
  command line without `--mcp` never reads the library — pass `--theme-file`.
- **Choosing a theme.** Ask the assistant to show the themes: `preview_themes`
  returns a grid labelled `Folio 3`, `Signal 2`…; say which one you want and
  `set_document_theme` writes it, refusing if the file changed since the
  preview. A library theme is written by its name, or by its identifier when the
  name would not read back (a comma, or a clash with another theme).
- **Presentations** run the projector mode in a child process
  (`deckperfect <deck> --present --present-control`): `esc` still ends them, and
  they close when the MCP client disconnects. Only full-screen mode exists.
- **Stdout** carries protocol messages only; warnings and logs go to `stderr`,
  which MCP clients show in their logs.

`Scripts/mcp-smoke.sh` runs an end-to-end session against the built executable.

## Fonts

Commercial theme files can call for 45 font families. Forty-three of those
families are free — OFL-1.1,
Apache-2.0 or ITF-FFL-1.0 — and can be installed legally. Only **Trim Mono** and
**Trim Poster** (Letters from Sweden) carry a commercial licence.

`OpenFontCatalog` maps every PostScript name the themes use onto the matching free
family, with its licence, its source and a chain of fallbacks that ship with macOS.
The resolution order is: `--substitute-font` → exact name → free family → system
fallbacks → system font. The style encoded in the name (`Inter-SemiBold`) is
reapplied when the family changes.

```sh
deckperfect --fonts                     # what is needed, what is there, what falls back on what
Scripts/fetch-open-fonts.sh             # preview
Scripts/fetch-open-fonts.sh --install   # downloads and installs into ~/Library/Fonts
```

The CLI does no networking: the script is separate and is run by hand. The
look-alikes chosen for the two commercial fonts are listed in `OpenFontCatalog`.

The bundled themes `zodiak`, `folio`, `signal` and `rally` ask for free families
too — Zodiak (Fontshare, ITF-FFL-1.0), Newsreader, DM Sans, Space Grotesk, IBM Plex
Sans and Mono, League Gothic, Barlow, Space Mono — all in the catalogue and in the
script. Without them they fall back on macOS families chosen to keep their character
(Didot, Charter, Avenir Next, DIN Condensed).

## Image filters

A background image is filtered when text is written over it, so that the text stays
legible. `deckperfect` reproduces the seven theme filters — `overlay`, `blur`,
`pixel`, `titillium`, `zurich`, `sketchnote`, `lettersFromSweden`,
`contrastSafeDuotone` — with CoreImage pipelines and the constants of the reference
implementation, not eyeballed approximations.

On a single image the modifiers in the alternative text apply:

```markdown
![original](photo.jpg)                       no filter
![filtered](photo.jpg)                       force the theme filter
![left bn](photo.jpg)                        black and white (also `bw`)
![right vivid](photo.jpg)                    pushed colour and contrast
![noir](photo.jpg)  ![chrome](photo.jpg)  ![fade](photo.jpg)
![sepia(0.7) vignette(0.5)](photo.jpg)       composable
![vignette(-0.5) blur(0.35) contrast(1.2)](photo.jpg)
![alpha(0.6) alt(A bar chart)](photo.jpg)
```

Controls: `saturation(0…2)`, `blur(0…1)`, `contrast(0…2)`, `brightness(-1…1)`,
`exposure(-2…2)`, `vignette(-1…1)`, `sepia(0…1)`, `sharpen(0…1)`. An explicit value
beats the preset, and any modifier replaces the theme filter. A negative vignette
brightens the edges.

The intensity of blur, pixels and halftone is independent of the resolution of the
photo: the effects are scaled by `image height / drawing height`.

## Supported syntax

A summary; the full manual, with the behaviour of every directive, is in
**[AUTHORING.md](AUTHORING.md)**.

**Structure** — `---` separates the slides (ignored inside a code block);
`slide-dividers: #, ##` uses headers as separators.

**Blocks** — headers `#`…`######`, paragraphs, ordered and unordered lists (nested
with two spaces), fenced code blocks with highlighting, quotes with the author on a
`-- Author` line, tables with alignment, horizontal rules, footnotes `[^1]:`,
presenter notes `^`.

**Inline** — `**strong**`, `*emphatic*`, `` `code` ``, `~~struck through~~`,
`[link](url)`, `[^reference]`, emoji `:smile:`, hand-written line breaks (a break
written in the source shows up in the PDF) and `<br>` where a real break is not
possible.

**Clickable links** — external links become PDF annotations. To jump from one slide
to another, declare the destination with `<a name="x"/>` and call it with
`[text](#x)`; a reference without a destination is reported.

**Full-width headers** — `# [fit] Title` grows until the line touches the margins;
`fit-header: #, ##` applies it automatically to the given levels.

**Formulas** — `$$…$$` on lines of its own for a block formula, `$$x$$` inside a
sentence for an inline one: it follows the size, the colour and the baseline of the
surrounding text.

**Code** — highlight.js highlighting over 194 languages.
`code-background: box(theme-name)`, `window(theme-name)` or `plain` pick the frame
among the 75 highlight.js themes; `window` adds the macOS-style title bar.
In the fence metadata: ```` ```swift, [.line-numbers: true], [.title: File.swift] ````.

**Diagrams** — a fence with the `mermaid` language becomes a vector diagram. The
colours follow the slide; `[.graph: #a, #b, #c, dark-mode(false)]` overrides them,
and `[.description: …]` gives the alternative text.
`[.graph: look(excalidraw)]` draws with the sketched stroke — wobbly shapes,
hatched fills, labels in a handwriting — and `font(Name)` picks that handwriting.

**Charts** — a `plot` fence (alias `chart`) with an Observable Plot JSON
specification: `{"marks": [{"type": "barY", "data": …, "options": …}]}`, with
`title`, `subtitle`, `caption` and legends, `dataFile` (CSV or JSON next to the
document) typed with `dataTypes`, and the `groupX`/`groupY`/`binX`/`binY`
transforms. The theme supplies fonts and colours; `[.plot-graph: #a, #b, #c]` picks
the colours of the series. Details in [AUTHORING.md](AUTHORING.md#charts).

**QR codes** — a `qr` fence with a link or ASCII text (up to 2,331 bytes) becomes a
vector QR code with its quiet zone, encoded locally from scratch (level M, byte
mode). Dark modules on a light tile: the theme's colours when they contrast at least
4.5:1, swapped on dark slides, black on white otherwise. Invalid content shows its
reason on the slide and as a warning. `Examples/qr-codes.md` shows them.

**SVG** — `![](diagram.svg)` is parsed and drawn natively.

**Hidden material** — whatever sits inside `<!-- … -->` never reaches the PDF.

**Images** — `![](x.png)` a full-page background (several images split into
columns), `![left]` / `![right]` a half-slide split, `![inline]` in the flow, plus
the modifiers `fit`, `fill`, `filtered`, `original`, `corner-radius(n)` and a
percentage. `background-image:` puts the same background on every slide.

**Document directives** — `theme`, `autoscale`, `slidenumbers`, `footer`,
`build-lists`, `slide-dividers`, `fit-header`, `aspect-ratio`, `title`, `language`,
`image-corner-radius`, `paragraphs-as-presenter-notes`, `default-code-language`.
They can also be written as YAML frontmatter, in a leading `---` block next to
Obsidian properties; a plain directive beats the YAML one.

**Slide directives** — `[.autoscale:]`, `[.background-color:]`, `[.text:]`,
`[.header:]`, `[.header-vertical-alignment:]`, `[.footer:]`, `[.hide-footer:]`,
`[.slidenumbers:]`, `[.slide-count:]`, `[.code-highlight:]`, `[.code-background:]`,
`[.list:]`, `[.quote:]`, `[.link:]`, `[.footnote:]`, `[.table-separator:]`,
`[.column]`, `[.end-columns]`.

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
