# Observable Plot charts: titles, legends, typed data, live datasets, TextBundle

**Date:** 18 December 2026
**Status:** implemented

## Intent

Deckset's release notes say: "Observable Plot charts support titles, subtitles,
captions, legends, typed CSV/JSON data, grouping and binning, with more faithful
styling in native slides and exports", and "Linked Plot datasets refresh when
files change, disappear or return. Text Bundle conversion includes available
datasets and updates their references for sharing."

deckperfect had a `plot` fence that rendered only with a custom bundle that
was never shipped: in practice every chart fell back to its JSON. This work makes charts real, with the public
Observable Plot, and adds the documented data and packaging behaviour.

## The Deckset behaviour reproduced

From the documentation topics `media/11-observable-plot`,
`formatting/10-footers-and-slide-numbers` and
`customization/01-configuration-commands`:

- A fenced `plot` block holds **JSON**, not JavaScript. Top-level options are
  Plot's (`width`, `height`, `x`, `y`, `color`, …) plus `title`, `subtitle`,
  `caption`, a top-level `data` shared by the marks, and `marks`: each with a
  `type`, optional `data`, optional `options`.
- `title`, `subtitle`, `caption` add plain text around the chart; `width` and
  `height` describe the chart area and the figure grows vertically.
- `legend: true` on `color`, `symbol` or `opacity` shows a legend; categorical
  and continuous colour legends. `color.scheme` / `color.range` win; otherwise
  the theme supplies colours and fonts.
- `dataFile` replaces inline `data` (top level, or on a mark), relative to the
  presentation; it wins over `data`. CSV needs a header row; JSON must be an
  array of objects or an object with a `data` array. No remote URLs.
- `dataTypes` per column: `string` (keeps leading zeros and empty cells),
  `number` (finite decimal or scientific), `boolean` (true/false, case
  insensitive), `date` (`YYYY-MM-DD` at midnight UTC, or ISO timestamps with an
  explicit timezone). Without `dataTypes`, CSV values are inferred as numbers,
  booleans, strings, or null for empty cells. Empty non-string cells and JSON
  null stay null. Invalid typed values report column and data row. A mark with
  its own data can declare its own `dataTypes`.
- One transform per mark: `"transform": {"type": "groupX"|"groupY"|"binX"|"binY",
  "outputs": {...}}`, reducers `count`, `sum`, `mean`. No chaining, no custom
  reducers, no JavaScript.
- Errors (malformed JSON, missing files or columns, invalid typed values,
  unsupported options) appear as **diagnostic figures** and as export warnings.
- While the presentation is open, affected charts refresh when a linked file is
  edited or replaced; a removed file shows an error figure; restoring it lets
  the chart recover without reopening.
- TextBundle conversion copies available datasets into `assets/plot-data` and
  updates their references; missing datasets keep their reference. Limitation:
  datasets in quoted YAML `footer`/`pause-screen` values are not reliably
  retained.
- A TextBundle can read datasets from its `assets` directory.

## Goals

1. Charts actually render, from public, freely licensed code fetched by
   `Scripts/fetch-engines.sh`.
2. Titles, subtitles, captions and legends in the output, styled from the theme
   (fonts and colours), identical in the PDF and on the projector (both draw the
   same vector page).
3. `dataFile`, `dataTypes`, top-level `data`, transforms — validated in Swift,
   with error messages that name the column, row, mark or file.
4. Diagnostic figures for chart errors, drawn natively.
5. Live datasets in `--present`.
6. `--textbundle <out.textbundle>`, and reading a `.textbundle` as input.

## Non-goals

- Interactive marks, tooltips, `raster`, `image`, `waffle` marks (documented as
  unsupported by Deckset too). They are refused with a message.
- Transform chaining and reducers other than `count`, `sum`, `mean` (refused, as
  documented).
- Reloading the Markdown itself during `--present`: deckperfect never did, and
  the release note concerns datasets only.
- TextBundle conversion of YAML frontmatter values: frontmatter is being built in
  parallel; the base only has one-line `footer:` commands, which cannot hold a
  chart.

## Approach

**Where Plot runs.** The old engine ran a custom bundle in `JavaScriptCore`
with a fake DOM, then handed the SVG to `WebVectorizer` (a headless
`WKWebView`) to become a vector PDF page. Plot's titles, captions and swatch
legends are HTML (`<figure>`, `<h2>`, `<h3>`, `<figcaption>`, `<div>`s), not
SVG, and Plot measures nothing but needs a real `document` for all of it. Since
the page that vectorises already has a real DOM, Plot now runs **in that page**:
`observable-plot.js` is loaded there as a user script, like Mermaid, and
`window.deckperfectPlot(request)` builds the marks, calls `Plot.plot`, styles
the figure with the theme and returns its PDF page. The bundle is the public D3
and Observable Plot UMD builds, concatenated by `fetch-engines.sh` (ISC).

*Rejected:* writing a fake DOM in JavaScript for `JSContext`. It would have to
implement CSS layout for HTML legends and headings, which then still have to be
drawn — exactly what WebKit does.

**What Swift does.** `PlotSpec` (pure, tested) parses the fence JSON, loads
`dataFile`s (with `PlotDataLoader`: CSV parser, JSON shapes, typing), applies
`dataTypes`, validates mark types and transforms, keeps the x order of
categorical data, and produces the request JSON. Dates cross into JavaScript as
`{"$date": <ms since epoch>}` and are revived into `Date`s. JavaScript only
executes.

**Theme.** `PlotTheme` collects: paragraph font (resolved by `FontResolver`, so
the free substitute is what WebKit draws), the header font and colour for the
title, text colour, a muted colour for subtitle and caption, background, and the
categorical palette: `[.plot-graph: …]` colours if given, else the theme's
accent colours (header colour, link colour, code colours) that have enough
contrast with the background, else Plot's default scheme. The palette is applied
as `color.range` only when the author wrote neither `scheme` nor `range`, and
only for categorical data (`type` not continuous) — a continuous scale keeps
Plot's interpolators, since a ramp from a handful of accent colours misleads.

**Diagnostic figure.** `PlotDiagnostic` draws a vector PDF page with CoreGraphics:
a framed box with "Chart error" and the message, in the theme's colours. Used
whenever the spec or the data fail and the engine is available; without the
engine, the old fallback (the JSON as code) stays, with the missing-engine
warning.

**Live datasets.** `PlotSpec.datasetReferences` tells which files a chart reads.
`DatasetMonitor` (pure, tested with an injectable file-state function) compares
signatures — existence, size, modification date, inode — and reports
`modified`, `removed`, `restored`. `DatasetWatcher` drives it with
`DispatchSource` file-system sources on the parent directories (catching
creation, deletion, atomic replacement) and on the files themselves (in-place
writes), debounced through an injectable scheduler. In `--present`,
`Presentation` maps each dataset to the slides that use it; on a change the
rasterizer drops those slides' layouts and bitmaps and the screens are
refreshed. The Plot cache is keyed on the resolved data, so a changed file never
serves a stale chart.

**TextBundle.** `TextBundleWriter` works on the Markdown source, not on the
parsed deck, so the text is preserved byte for byte except the rewritten
references. It walks lines tracking fences; inside `plot`/`chart` fences it
rewrites the JSON string values of `dataFile` (and the legacy string `data`)
that resolve to files, copying them to `assets/plot-data/`; outside fences it
rewrites local image references `![…](path)` to `assets/`. Name clashes get a
numeric suffix. Missing files produce a warning and keep their reference.
`info.json` is TextBundle v2 with `type` `net.daringfireball.markdown`.

## Decisions taken without the user

1. **Plot runs in WebKit, not JavaScriptCore**; the private fake-DOM bundle is
   no longer required. `fetch-engines.sh` now builds `observable-plot.js` from
   D3 7.9.2 + Plot 0.6.19 (npm, ISC).
2. **Default palette** from the theme accent colours, only for categorical
   colour scales without an authored `scheme`/`range`; continuous scales keep
   Plot's scheme.
3. **Fonts**: title in the theme's header-1 font and colour, everything else in
   the paragraph font; sizes are Plot's scale (chart text ~12 px at 640 px,
   title 20 px, subtitle 15 px, caption 12 px), then the whole figure is scaled
   onto the slide as before.
4. **Without `dataTypes`, no date inference** (the documentation lists numbers,
   booleans, strings and null only). `true`/`false` inference is case
   sensitive as before; typed `boolean` is case-insensitive as documented.
   Leading-zero values like `0001` are inferred as numbers, as documented
   ("declare types when the distinction matters").
5. **Legacy `"data": "file.csv"`** (a string) keeps working as an alias of
   `dataFile`.
6. **The x-order rule** (categorical x keeps the order of the file) stays, and
   now also looks at the top-level data.
7. **Diagnostic figure** instead of the JSON code when the engine exists but the
   chart fails; JSON code when the engine is missing (unchanged).
8. **Watcher debounce** 0.15 s; events from directory sources and file sources
   both trigger a full re-check of the signatures, which is cheap.
9. **TextBundle output must end in `.textbundle`**; an existing bundle at that
   path is replaced, any other existing path is refused. `--textbundle` writes
   the bundle and no PDF; it cannot be combined with `--present`.
10. **Images are copied too** (the TextBundle format expects all assets inside),
    remote URLs are left alone.
11. **Reading a `.textbundle`** as input renders its `text.md`/`text.markdown`;
    datasets not found next to the text are also looked up in
    `assets/plot-data/` and `assets/`.
12. **YAML frontmatter** values are not handled (not on this base); noted in
    the PR.
