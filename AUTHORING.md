# Writing decks for deckperfect

A reference for the Markdown a deck is written in: what the parser recognises, what
each directive does, and where the behaviour differs from the Markdown you are used
to.

Everything described here is implemented. Where a feature exists in the syntax but
has no effect on the output, it is marked as such — the parser still recognises it,
because an unrecognised key would stop the reading of the preamble.

---

## 1. The shape of a document

A deck is one Markdown file. It has an optional block of metadata at the top, then
slides separated by `---`.

```markdown
theme: dark
slidenumbers: true
footer: My talk · a conference

# First slide

---

# Second slide

Some text.
```

**The metadata block** runs from the first line until a line that is not a
`key: value` pair. Blank lines inside it are allowed once at least one directive has
been read. Every key must be one the parser knows: an unknown key is skipped with a
warning on `stderr`, and the reading of the preamble carries on.

If you want a document to start with text that looks like a directive, put a blank
line before it.

**YAML frontmatter.** The same document directives can be written as a YAML block
delimited by `---`, at the very start of the file — the place where Obsidian and
other editors keep note properties:

```markdown
---
title: Quarterly results
theme: Zodiak, 1
autoscale: true
slidenumbers: true
tags: [work, quarterly]
footer: '**Draft**'
pause-screen: |
  # Back in 10 minutes

  Please leave your questions in the chat.
---

# Quarterly results
```

- Only the top-level keys the parser knows are read, case-insensitively, with the
  same meaning as their plain spelling. Every other property — `tags`, `aliases`,
  `created`, nested custom properties — is ignored silently and never reaches a
  slide. A list or a mapping under a known key (`theme: [Zodiak, 1]`) is not a
  value: it is skipped with a warning.
- YAML quoting applies. An unquoted `#` after a space starts a comment, so quote
  hex colours (`background-color: '#F7F4ED'`); quote values containing `: ` and
  values starting with `*`. Single quotes escape a quote by doubling it (`'it''s'`),
  double quotes take backslash escapes (`"a\tb"`).
- Multiline values use a literal block, `|`, with indented lines (`>` folds them into
  one paragraph; `|-` / `|+` strip or keep the trailing newlines). The `<<<` /
  `>>>` form is not YAML and does not belong in the block.
- Booleans are written as in the plain preamble: `true`, `yes`, `on` are true,
  `false`, `no`, `off` are false; an empty value counts as true.
- Plain directives before or after the block, still in the preamble, **override**
  the YAML ones. Slide directives override both, as usual.
- Only one block is read. After it, `---` is the slide separator again.
- The block is frontmatter only if it closes with another `---` and is a YAML
  mapping. A document that opens with `---` followed by a heading, a paragraph or a
  list just opens with a separator, as before. A block that looks like frontmatter
  but is not valid YAML (say `title: Q3: results`, unquoted) is **left on the
  first slide** with a warning naming the line, so the mistake shows.
- Supported YAML: block and flow mappings and sequences, nested; plain, quoted and
  block scalars; comments. Anchors are skipped; aliases (`*a`), tabs in indentation
  and complex keys make the block invalid.

**The slide separator** is a line of three or more dashes, possibly spaced
(`---`, `- - -`). It is ignored inside a fenced code block, so a deck about Markdown
can show one. Leading and trailing empty slides are dropped; a slide holding nothing
but directives produces no slide at all.

**Headers as separators.** With `slide-dividers: #, ##` a header of those levels
starts a new slide, provided the current one already has content:

```markdown
slide-dividers: #

# Opening
text

# Second slide
more text
```

---

## 2. Text

### Blocks

| Syntax | Result |
|---|---|
| `# …` … `###### …` | headers, levels 1 to 6 |
| a plain line | paragraph |
| `- item` / `* item` / `+ item` | bullet list |
| `1. item` / `1) item` | ordered list, numbered from the source |
| `> quote` | block quote |
| `-- Author` | the author of the quote above it |
| `` ```lang `` … `` ``` `` | fenced code block (`~~~` works too) |
| `\| a \| b \|` | table |
| `---`, `***`, `___` | horizontal rule (but `---` alone separates slides) |
| `[^1]: text` | footnote definition |
| `^ text` | presenter note |

**Lists nest by two spaces per level**, not four:

```markdown
- first level
  - second level
    - third level
```

Bulleted and numbered lists behave the same way. Consecutive lines without a marker
continue the previous item.

**The author of a quote is written outside the quote**, on a line starting with
`--`, and may be separated from it by blank lines:

```markdown
> Simplicity is the ultimate sophistication.

-- Leonardo da Vinci
```

Careful: any line starting with `--` right after a quote is absorbed as the author.

**Tables** need a header row and a delimiter row; the colons set the alignment:

```markdown
| Left | Centre | Right |
|:-----|:------:|------:|
| a    | b      | c     |
```

### Inline

| Syntax | Result |
|---|---|
| `**strong**` | bold |
| `*emphatic*` or `_emphatic_` | italic |
| `` `code` `` | inline code |
| `~~struck~~` | strikethrough |
| `[text](https://example.com)` | link |
| `[^1]` | footnote reference |
| `:smile:` | emoji |
| `$$x$$` | inline formula |
| `<br>` | line break |
| `<a name="x"/>` | an anchor to link to |

The parser is a linear scan in the Sundown style, **not CommonMark**. Two
consequences worth knowing:

- **An opening delimiter cannot be followed by a space.** `* not italic *` stays
  text; `*italic*` does not.
- **`_` is a delimiter like `*`.** A name such as `does_not_exist` comes out as
  `does` + italic `not` + `exist`. Use backticks for identifiers with underscores.

**A line break written by hand is honoured.** Unlike most Markdown renderers,
adjacent lines of a paragraph are *not* joined into one line:

```markdown
This line breaks here
and carries on below.
```

Where a real line break is not possible — in a header or in a footer — use `<br>`,
`<br/>` or `<br />`.

**Emoji** use Slack-style names: `:smile:`, `:+1:`, `:rocket:`. About three hundred
of the most used names are mapped; a name that is not there stays written as it is,
so `at 10:30: we leave` is left alone.

### Full-width headers

`[fit]` grows the header until its longest line touches the margins:

```markdown
# [fit] A title that fills the slide
```

`fit-header: #, ##` applies it automatically to the given levels, with no need to
write `[fit]` on each one.

### Footnotes

```markdown
The claim needs a source.[^1]

[^1]: Where the claim comes from.
```

The definitions settle at the bottom of the content area, above the footer,
whatever position they occupy in the file.

### Presenter notes

A line starting with `^` is a note for the presenter. It never appears on the slide:
it shows up in the presenter window under `--present`, and on a separate page with
`--notes`.

```markdown
# The slide

^ Remember to mention the second case.
```

With `paragraphs-as-presenter-notes: true` every paragraph of the deck becomes a
note instead, which suits a document written as prose and presented as headers.

### Hidden material

Whatever sits inside an HTML comment never reaches the output, on one line or over
several:

```markdown
<!-- a note to myself, not for the audience -->

Text <!-- an aside --> that stays.
```

Inside a fenced code block the comment stays, so a deck about HTML can show one.

### Links between slides

Declare the destination with an anchor and point at it with a `#` link:

```markdown
# Summary

See [the details](#details).

---

<a name="details"/>

# Details
```

The anchor produces no text and takes up no space: a line holding only an anchor
does not add a line to the slide, and does not take away the «headers only» style.
`<a name='x'>`, `<a id="x"/>` and `<a name="x"></a>` all work. A link to an anchor
no slide declares is reported on `stderr` and left out of the PDF, because a
dangling destination makes the file malformed.

---

## 3. Images

```markdown
![](photo.jpg)                     background, filling the whole slide
![left](photo.jpg)                 split: image on the left, content on the right
![right](photo.jpg)                split: image on the right
![inline](photo.jpg)               in the flow of the text
```

The path is relative to the document. Remote images (`http://`, `https://`) are
**not** downloaded — the CLI does no networking — and are reported among the
unsupported resources. `.svg` files are read and drawn natively.

**Several background images on one slide split into columns.** Write them on
consecutive lines of the same paragraph:

```markdown
![](one.jpg)
![](two.jpg)
![](three.jpg)
```

`background-image: texture.png` in the preamble puts the same background on every
slide; a background declared on a slide replaces it there.

### Modifiers

Everything that is not placement goes in the alternative text, separated by spaces
or commas:

```markdown
![left, fit, filtered, 60%](photo.jpg)
```

| Modifier | Effect |
|---|---|
| `fit` | contains the image instead of filling (shows it whole) |
| `fill` | fills and crops, proportionally and centred — the default |
| `60%` | scales the image to that percentage |
| `scale(0.6)` | the same, as a fraction |
| `filtered` | forces the theme filter |
| `original` | removes the theme filter |
| `corner-radius(24)` | rounds the corners, in points |
| `alpha(0.6)` | opacity |
| `alt(A bar chart)` | the alternative text, with its original casing |
| `informative`, `decorative` | accessibility hints; consumed, no effect yet |

**Whatever is left over after the modifiers becomes the alternative text**, so
`![a bar chart](x.png)` works as expected. Use `alt(...)` when the text would
collide with a modifier name.

### Filters

A background image is filtered when there is text over it, so that the text stays
legible. The filter comes from the theme. On a single image these presets and
controls override it:

| Preset | |
|---|---|
| `bn` or `bw` | black and white |
| `vivid` | pushed colour and contrast |
| `noir`, `chrome`, `fade` | photographic presets |

| Control | Range |
|---|---|
| `saturation(n)` | 0…2 |
| `contrast(n)` | 0…2 |
| `brightness(n)` | −1…1 |
| `exposure(n)` | −2…2 |
| `blur(n)` | 0…1 |
| `sepia(n)` | 0…1 |
| `sharpen(n)` | 0…1 |
| `vignette(n)` | −1…1, negative brightens the edges |

They compose, and an explicit value beats the preset:

```markdown
![vivid saturation(0.9) vignette(-0.4)](photo.jpg)
```

Any modifier replaces the theme filter. `Examples/filters.md` shows them one by
one.

---

## 4. Code

````markdown
```swift
let answer = 42
```
````

The language drives highlight.js, which covers 194 languages. Without the engine
installed, an internal highlighter takes over and a warning says which file is
missing.

**The metadata line** takes the language first, then comma-separated commands:

````markdown
```swift, [.line-numbers: true], [.title: Location.swift]
let answer = 42
```
````

| Command | Effect |
|---|---|
| `[.line-numbers: true]` | a right-aligned column of line numbers |
| `[.title: File.swift]` | a title, shown only with the `window` frame |
| `[.description: …]` or `[.desc: …]` | alternative text, for diagrams |

**The frame** comes from `code-background:`, in the preamble or on a slide:

```markdown
[.code-background: window(github-dark)]
```

- `box(theme-name)` — a rounded panel with the background and the syntax colours of
  that highlight.js theme
- `window(theme-name)` — the same, plus a macOS-style title bar with the three dots,
  where `[.title:]` shows up
- `plain` — no frame, back to the colours of the presentation
- a flat colour (`#1d1f21`) — an extension of `deckperfect`

The theme names are the 75 highlight.js stylesheets: `github-dark`, `nord`,
`monokai`, `solarized-light`, and so on. An unknown name is reported, with a few of
the available ones listed.

**`default-code-language:`** (also spelled `code-language:`) sets the language for
fences that do not declare one.

### Progressive highlighting

`[.code-highlight:]` before a fence highlights those lines and dims the rest:

````markdown
[.code-highlight: 2-3, 5]
```swift
a
b
c
d
e
```
````

Repeat it to build a sequence. Each directive is one step under `--present`; in the
PDF the last one is what you see:

````markdown
[.code-highlight: 1]
[.code-highlight: 2-3]
[.code-highlight: all]
```swift
…
```
````

`all` and `none` are real steps that show the block with nothing dimmed. A
directive that precedes no fence applies to every code block on the slide.

---

## 5. Formulas, diagrams and charts

### Formulas

`$$` on lines of its own gives a block formula:

```markdown
$$
E = mc^2
$$
```

`$$x$$` inside a sentence gives an inline one, which follows the size, the colour
and the baseline of the text around it:

```markdown
The slope $$a$$ of the line.
```

A price is safe: without a closing marker, `It costs $$ and no more` stays text.

### Diagrams

A fence with the `mermaid` language becomes a vector diagram:

````markdown
```mermaid, [.description: Cash flow]
graph LR
  A[Start] --> B[End]
```
````

The colours follow the palette of the slide, so a diagram looks like the deck it
sits in. `[.graph:]` overrides them:

```markdown
[.graph: #ffffff, #aaffff, #000000, dark-mode(false)]
```

Up to three base colours, plus options:

| Option | Effect |
|---|---|
| `dark-mode(true\|false)` | forces the Mermaid dark theme |
| `look(hand-drawn)` or `look(excalidraw)` | the sketched stroke |
| `look(classic)` | the crisp stroke, the default |
| `font(Chalkboard SE)` | the typeface of the labels |

The stroke can also be named on its own: `[.graph: excalidraw]`. It is honoured by
the node diagrams (flowchart, state, class, block); sequence, gantt and pie draw
crisp regardless. With the sketched stroke the labels move to the first installed
handwriting among Excalifont, Virgil, Comic Sans MS, Bradley Hand, Chalkboard SE,
Noteworthy and Marker Felt.

A definition Mermaid rejects does not stop the render: the slide shows the
definition in a monospaced font and the error goes to `stderr`.

### Charts

A `plot` fence (alias `chart`) holds an [Observable Plot](https://observablehq.com/plot/)
specification written in **JSON**, not JavaScript. Plot's top-level options go at
the top level; `marks` is a list, each mark with a `type`, optional `data` and
`options`:

````markdown
```plot, [.description: "Beta has seven orders, compared with four for Alpha."]
{
  "width": 480,
  "height": 280,
  "title": "Orders by team",
  "subtitle": "This quarter",
  "caption": "Source: team records",
  "color": {"legend": true},
  "data": [
    {"team": "Alpha", "orders": 4},
    {"team": "Beta", "orders": 7}
  ],
  "marks": [
    {"type": "barY", "options": {"x": "team", "y": "orders", "fill": "team"}},
    {"type": "ruleY", "data": [0]}
  ]
}
```
````

The top-level `data` is shared: a mark without data of its own uses it. Common
marks are `barX`, `barY`, `line`, `lineY`, `dot`, `areaY`, `rectY`, `ruleY` and
`text`; any Plot mark that draws a static figure is accepted. Interactive marks
(`tip`, `pointer`, `crosshair`), `raster`, `image` and the waffles are refused with
a message, as are unknown mark types.

**Titles, legends, styling.** `title`, `subtitle` and `caption` add plain text
around the chart; `width` and `height` are the chart area, and the figure grows
vertically to hold headings, legends and caption, which wrap. `legend: true` on
the `color`, `symbol` or `opacity` scale shows its legend — swatches for
categories, a gradient for continuous colour. The chart takes the theme: axes and
labels in the paragraph font and text colour, the title in the font and colour of
the first header, subtitle and caption in a muted text colour, the slide's
background. Categorical colours come from `[.plot-graph: #a, #b, #c]` if the slide
declares it, else from the coloured accents of the theme (when it has at least
three), else from Plot's default scheme; `color.scheme` or `color.range` in the
specification always win. A continuous scale keeps Plot's interpolator. Bars and
lines of a single series are drawn in the text colour.

**Data from a file.** `dataFile` replaces `data`, at the top level or on a mark:

````markdown
```plot
{
  "dataFile": "sales.csv",
  "dataTypes": {"id": "string", "date": "date", "revenue": "number"},
  "marks": [{"type": "lineY", "options": {"x": "date", "y": "revenue"}}]
}
```
````

Paths are relative to the presentation; inside a TextBundle a name not found next
to `text.md` is also looked up in `assets/plot-data/` and `assets/`. CSV needs a
header row (quotes, commas and line breaks inside quotes are fine). JSON must be an
array of objects or an object with a `data` array. If both `dataFile` and `data`
are present, the file wins. Remote URLs are refused. The older spelling — `"data"`
written as a file name — still works.

Without `dataTypes`, CSV values are inferred: numbers, `true`/`false`, strings, and
null for empty cells. Declare a column's type when it matters:

| Type | Behaviour |
|---|---|
| `string` | Kept as written: leading zeros and empty cells stay |
| `number` | A finite decimal or scientific value |
| `boolean` | `true`/`false`, in any case |
| `date` | `YYYY-MM-DD` at midnight UTC, or an ISO timestamp with an explicit zone (`Z`, `+01:00`) |

Empty non-string cells and JSON `null` stay null. A value that does not match its
type stops the chart with a message naming the file, the column and the data row.
`dataTypes` also applies to inline `data`, and a mark with its own data can
declare its own.

**Group and bin.** One transform per mark — `groupX`, `groupY`, `binX`, `binY` —
with the reducers `count`, `sum` and `mean`. Input channels and bin settings stay
in `options`:

```json
{"type": "barY",
 "transform": {"type": "groupX", "outputs": {"y": "sum"}},
 "options": {"x": "region", "y": "revenue"}}
```

```json
{"type": "rectY",
 "transform": {"type": "binX", "outputs": {"y": "count"}},
 "options": {"x": "units", "thresholds": [0, 20, 40, 60], "domain": [0, 60]}}
```

`sum` and `mean` need their input channel (`"y": "revenue"` above); `count` does
not. Chaining, other reducers and JavaScript are refused.

The x axis keeps the order of the data — a column of months would otherwise come
out sorted alphabetically — unless the specification declares its own
`"x": {"domain": [...]}` or `"x": {"type": ...}`.

**Errors.** Malformed JSON, a missing file or column, a value of the wrong type, an
unsupported mark or transform: the chart is replaced by a *diagnostic figure*
saying what is wrong, and the same message goes to `stderr` (and trips `--strict`).
Without the Observable Plot engine the slide shows the JSON in a monospaced font
instead, with a warning naming the missing file.

**Live data.** With `--present`, a dataset that is edited or replaced on disk
redraws the slides that read it; a removed file shows the diagnostic figure, and
putting it back brings the chart back, without restarting. The Markdown itself is
reloaded only with `--watch`: then every save shows the new version of the deck
on screen, at the same slide.

**Sharing.** `deckperfect talk.md --textbundle talk.textbundle` packs the deck with
its datasets (in `assets/plot-data/`) and images (in `assets/`), rewriting their
references; a dataset that is missing keeps its reference, with a warning. Charts
written inside a quoted YAML `footer` or `pause-screen` value are not rewritten:
put them on a regular slide, or use a multiline block or a YAML literal block (`|`).

`[.description: "..."]` (or `[.desc: ...]`) on the opening fence describes the
chart.

### QR codes

A `qr` fence turns a link or any ASCII text into a QR code, generated locally:

````markdown
# Get the project materials

[Open the project website](https://example.com/project)

```qr, [.description: Open the project website]
https://example.com/project
```
````

`[.description: …]` (or `[.desc: …]`, quotes allowed) says where the code leads,
for the accessible exports; it does not change what is encoded. Put a readable link
next to the code too, so nobody has to scan.

- **What it encodes:** the text of the fence, its lines joined by newlines, with
  the leading and trailing blank space trimmed. ASCII only, up to 2,331 bytes; tab
  and newline are fine. For a URL with accents or other scripts, percent-encode the
  path and query and use the ASCII form of the host name.
- **Invalid content** — empty, non-ASCII, another control character, too long —
  does not stop the render: the slide shows a tile with the reason, and the same
  reason goes to `stderr` as a warning (so `--strict` fails).
- **Size:** a square as wide as the column, but at most half the height of the
  content area; autoscale shrinks it with the rest. It follows the paragraph
  alignment.
- **Sharp:** the modules are vector rectangles in the PDF, and snap to whole pixels
  on the projector. The four-module quiet zone is always drawn.
- **Colours:** dark modules on a light tile. The paragraph colour and the slide
  background are used when both are opaque and contrast at least 4.5:1 — on a dark
  slide they are swapped, so the code sits on a light tile — otherwise black on
  white.

The code uses error correction level M, in byte mode, in the smallest version that
holds the text.

---

## 6. Columns

`[.column]` opens a column; everything until the next `[.column]`, the next
`[.end-columns]` or the end of the slide belongs to it:

```markdown
# Comparison

[.column]

## Before

- slow
- manual

[.column]

## After

- fast
- automatic
```

Columns have weights, not fixed widths, and each is laid out on its own before the
groups are aligned vertically. `[.end-columns]` goes back to full-width content on
the same slide.

With `uniform-column-scaling: true` every column would share one autoscale factor —
the directive is read but **has no effect yet**.

---

## 7. Directives

Two surfaces, with the same keys spelled differently.

**Document directives** go in the preamble, one per line, as `key: value`. They
apply to the whole deck.

**Slide directives** are written `[.key: value]` on a line of their own, anywhere in
the slide, and apply to the slide they are in. A slide directive beats the document
one. A bare `[.key]` counts as true.

```markdown
autoscale: true          ← the whole deck

# A slide

[.autoscale: false]      ← this slide only
```

### Document directives

| Key | Value | Effect |
|---|---|---|
| `theme` | `dark` or `Zodiak, 2` | bundled theme, optionally with a variant (see [Themes](#themes)) |
| `title` | text | the document title (PDF metadata) |
| `language` | `en`, `it`, … | the document language |
| `aspect-ratio` | `16:9` or `4:3` | the slide shape |
| `slide-dividers` | `#, ##` | header levels that start a new slide |
| `fit-header` | `#, ##` | header levels that get `[fit]` automatically |
| `background-image` | a path | the same background on every slide |
| `image-corner-radius` | a number | rounded corners for every image |
| `paragraphs-as-presenter-notes` | boolean | every paragraph becomes a note |
| `default-code-language`, `code-language` | a language | the default for bare fences |

Most slide directives can also be written in the preamble, without brackets, to
apply to the whole deck: `autoscale`, `footer`, `build-lists`, `slide-transition`,
`slidenumbers`, `slide-count`, `background-color`, `text`, `header`, `quote`,
`link`, `footnote`, `list`, `code-background`, `graph`, `plot-graph`.

**Four exceptions, which only work in brackets, on a slide:**
`[.hide-footer:]`, `[.header-vertical-alignment:]`, `[.table-separator:]` and
`[.code-highlight:]`. Written in the preamble they are reported as unknown
directives and the line is ignored — which is a quirk of the directive tables, not
a deliberate design.

### Slide directives

| Key | Value | Effect |
|---|---|---|
| `[.autoscale: …]` | boolean | shrinks the content until it fits |
| `[.build-lists: …]` | boolean | list items appear one at a time under `--present` |
| `[.footer: …]` | text | the footer of this slide |
| `[.hide-footer: …]` | boolean | hides the footer here |
| `[.slidenumbers: …]` | boolean | shows the slide number |
| `[.slide-count: …]` | boolean | adds the total («3 of 20») |
| `[.background-color: …]` | a colour | the background |
| `[.text: …]` | a colour | the body text |
| `[.header: …]` | a colour | the headers |
| `[.header-vertical-alignment: …]` | `top`, `center`, `bottom` | where the headers sit |
| `[.quote: …]` | a colour | quotes |
| `[.link: …]` | a colour | links |
| `[.footnote: …]` | a colour | footnotes |
| `[.table-separator: …]` | a colour | the rules of a table |
| `[.list: bullet-character(→)]` | a character | the bullet |
| `[.code-background: …]` | see §4 | the frame around code |
| `[.code-highlight: …]` | `2-4, 7`, `all`, `none` | highlighted lines |
| `[.graph: …]` | see §5 | diagram colours and stroke |
| `[.plot-graph: …]` | colours | chart colours |
| `[.slide-transition: …]` | see §8 | the transition, under `--present` |
| `[.column]`, `[.end-columns]` | — | columns |

**Colours** accept `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(…)`, `rgba(…)` and the
common CSS names.

**Booleans** accept `true`, `yes`, `on`, `1` and the empty value; anything else is
false.

### Themes

`theme: Name, n` picks a bundled theme and, optionally, its colour variant, counted
from 1 as the swatches in a theme picker. The name is matched without regard to case
or spaces: `theme: Zodiak`, `theme: zodiak` and `-t ZODIAK` are the same theme. On
the command line `-t` and `-v` win over the deck. A deck naming a theme that is not
bundled (written for another app, say) is drawn with `plain`; `-t` with an unknown
name is an error.

| Theme | Character | Variants |
|---|---|---|
| `plain` | Helvetica Neue, neutral | light, warm |
| `dark` | Helvetica Neue on dark grounds | midnight, forest |
| `ink` | Georgia on paper | paper |
| `zodiak` | the Zodiak display serif with DM Sans; centred title and quote slides, ✦ bullets, photos blurred under a veil | nocturne, vellum, eclipse, rose |
| `folio` | Newsreader throughout, sub-heads in tracked small capitals, italic quotes, book margins | ivory, sage, library, harbour |
| `signal` | Space Grotesk titles, IBM Plex Sans text, monospaced uppercase labels, content anchored at the top, pixellated photos | terminal, beacon, hazard, radar |
| `rally` | League Gothic capitals at poster sizes, Barlow text, saturated grounds | varsity, flare, pitch, chalk |

```markdown
theme: Folio, 3
```

draws the deck with Folio's third variant, *library*. Every variant of the four
newer themes keeps its text at WCAG AA contrast (4.5:1) on its background. Their
fonts are free: `Scripts/fetch-open-fonts.sh --install` fetches them, and without them
each theme falls back on macOS families of the same kind.

To choose by eye, `deckperfect talk.md --choose-theme` shows the deck in every
theme and variant and writes the `theme:` line for you; through MCP,
`preview_themes` and `set_document_theme` do the same from an AI assistant.

### Recognised but without effect

These are accepted so that they do not derail the preamble, and then ignored:
`uniform-column-scaling`, `table`, `math`, `code`, `pause-screen`,
`pause-screen-image`, `pause-screen-text`, `time-budget`.

`slide-transition` and `build-lists` have no effect in the PDF — a page has no
states — but do under `--present`.

---

## 8. Presenting

`deckperfect talk.md --present` opens the deck on screen. Two features belong to
the Markdown rather than to the command line.

### Build steps

There are two kinds, and no others.

**Lists**, with `build-lists: true`, appear one item at a time, nested items
included. The first step shows the slide with every item hidden.

**Code**, with several consecutive `[.code-highlight:]` directives, advances one
directive per step.

The space is reserved from the start: the items do not move as they appear, and the
autoscale does not change from one step to the next. The PDF always shows the last
step.

### Transitions

```markdown
slide-transition: fade(0.5)
```

The declared transition is the one the slide is *entered* with; going back it plays
in reverse — except `doorway`, `cube`, `crossZoom` and `dots`, below. Nothing
animates between the build steps of one slide.

| Name | Arguments |
|---|---|
| `fade` | duration |
| `fadeThroughColor` | duration, colour |
| `zoom` | duration |
| `push` | duration, direction |
| `reveal` | duration, direction |
| `doorway` | duration |
| `cube` | duration |
| `crossZoom` | duration |
| `dots` | duration |
| `none`, `false` | — |

The arguments go in parentheses, comma-separated, in any order: a number is the
duration in seconds (0.3 without one), a keyword is the direction — `horizontal`,
`vertical`, `leftToRight`, `rightToLeft`, `topToBottom`, `bottomToTop` — and a
colour applies to `fadeThroughColor`. `slide-transition: true` turns on the default
`fade`.

```markdown
[.slide-transition: push(vertical, 0.4)]
[.slide-transition: fadeThroughColor(#101010)]
```

`doorway`, `cube`, `crossZoom` and `dots` play only when advancing by one slide:
going back, the slide simply changes. Their duration must be greater than zero —
`cube(0)` is reported and plays with the default — and `crossZoom` becomes a
`fade` where the blur filter is not available.

```markdown
slide-transition: doorway(0.8)
[.slide-transition: dots(0.7)]
```

Seven other names — `move`, `wipe`, `wipeFromCenter`, `barnDoor`, `flip`, `iris`,
`spotlight` — are read but render as `fade`, with a warning.

---

## 9. How the layout decides

Three mechanisms govern what a slide looks like. Knowing them explains most
surprises.

**The style group comes from the composition of the slide.** Six booleans —
headers only, quote only, a left image, a right image, a footer, a 4:3 deck — pick
the group of the stylesheet. A slide of headers only is typeset larger than the
same headers with a paragraph underneath; a slide with a split image gets a smaller
body and tighter list indents. To change how a slide is typeset, change what is on
it.

**The spacing is optical.** The distance between two blocks is measured from the
baseline of the last line of the first to the cap-height of the first line of the
second, as a multiple of the font size — not as a fixed margin. Blank lines in the
source do not add space; they only separate blocks.

**The autoscale is a binary search.** With `autoscale: true` the whole slide is laid
out again and again, at smaller and smaller scales, until the content fits. It works
on the total height, so the font follows. Without it, content that does not fit
overflows and a warning says by how many points.

**Vertical centring** happens on its own when the slide holds a single block, only
headers, only a quote, or a medium.

---

## 10. Checking your deck

```sh
deckperfect talk.md                 # → talk.pdf
deckperfect talk.md --strict        # exit 1 if there is any warning
deckperfect talk.md --debug-frames  # draws the frame of every node
deckperfect --fonts                 # which fonts are needed and what is installed
deckperfect talk.md --watch         # writes the PDF again on every save
```

Warnings go to `stderr` and are worth reading. The ones you will meet:

| Warning | What it means |
|---|---|
| `the content overflows by N pt` | the slide is too full; add `[.autoscale: true]` or cut |
| `font not installed X → Y` | a theme font is missing; `Scripts/fetch-open-fonts.sh --install` |
| `images not found: …` | a path is wrong, or relative to the wrong directory |
| `unknown document directive: «x»` | a typo in the preamble; the line was ignored |
| `internal link with no destination` | a `[…](#x)` with no matching `<a name="x"/>` |
| `engine not available — «…» is missing` | see «External engines» in the README |
| `unknown highlight.js theme: «x»` | a typo in `code-background: box(x)` |

`--strict` turns any of them into a failed render, which is what you want in a
Makefile or in CI.

An AI assistant connected to `deckperfect --mcp` (see «MCP server» in the README)
reads the same warnings slide by slide with `inspect_slides`, checks the fit of
each slide with `inspect_slide_layout`, and renders single slides to PNG to look
at them — a quick loop while writing.

The decks in `Examples/` exercise everything described here: `showcase.md` for the
whole engine, `filters.md` for the image filters, `media.md` for backgrounds and
columns, `demo.md` for the basics.
