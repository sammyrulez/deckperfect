# Migration to cross-platform Rust

A feasibility analysis and a plan for taking `deckperfect` from Swift/macOS to
Rust, compilable on macOS, Linux and Windows (x86_64 and aarch64).

This document **holds no code to run**: it is the map of the ground, the choice of
the stack, the points where the PDF will change, and the order in which to proceed.

- Starting state: 8,812 lines of Swift, `swift-tools-version:5.9`, `platforms: [.macOS(.v13)]`
- External dependencies: **none**. Everything that is not project code is an Apple system framework
- Reference feature set: [README.md](README.md) and [AUTHORING.md](AUTHORING.md)

> **The five directional decisions have been taken: see [§11](#11-decisions-taken).**
> The rest of the document is already written accordingly. Where a choice closed an
> alternative, the alternative stayed in the text with its rationale, in case the
> conditions change.

---

## 1. Why the migration is not a plain language port

Swift already compiles on Linux and Windows. If the language were the problem,
there would be nothing to do. The problem is that **the entire output layer of the
project is an Apple framework**, and on Linux Swift's Foundation brings along
neither CoreGraphics, nor CoreText, nor CoreImage, nor ImageIO, nor JavaScriptCore.

The project boasts «no external dependencies». Read the other way round, that same
virtue is the constraint: the dependencies are all there, they are simply
preinstalled and cannot be moved. Migrating to Rust consists of **making those
dependencies explicit and replacing them with portable crates**.

Rewriting in Rust only makes sense if this premise is accepted: you do not
translate code, you **reimplement the graphics layer** and translate everything
else.

### The Apple surface, by frequency

| Symbol | Occurrences | Nature |
|---|---:|---|
| `CGFloat` | 301 | scalar type — `f32`/`f64`, trivial |
| `CGPoint` / `CGRect` / `CGSize` | 115 | pure geometry — `euclid` or structs of our own, trivial |
| `CTFont` | 41 | **font metrics and resolution** |
| `NSAttributedString` (+ `Mutable`) | 39 | the rich text model |
| `CGColor` | 23 | colour — trivial |
| `CGContext` | 22 | **drawing context and PDF output** |
| `CGImage` | 22 | bitmaps |
| `applyingFilter` / `kCI*` / `CIImage` | 55 | **CoreImage pipeline** |
| `CTFrame` / `CTLine` / `CTRun` / `CTFramesetter` | 36 | **text layout and shaping** |
| `CGPath` / `CGAffineTransform` | 23 | vector geometry |
| `JSContext` | 8 | **JavaScript engine** |
| `CGImageSource` / `CGImageDestination` | 5 | image decoding and re-encoding |

The 416 uses in bold are the real work. The others are mechanical substitutions.

### Lines by difficulty

| Class | Lines | Modules | What kind of work |
|---|---:|---|---|
| **A — pure logic** | ~3,770 | `Markdown/`, `Model/`, `Options/`, `Theme/`, `EmojiShortcodes`, `OpenFontCatalog`, `HighlightTheme`, `CodeHighlighter`, `EngineResources`, `DeckPerfect` | Mechanical translation. The Markdown parser, the stylesheet cascade, the font catalogue, the 75 highlight.js themes: no system API, only strings, dictionaries and numbers. Rust is more verbose on strings (UTF-8 bytes instead of `Character`), but the logic carries over 1:1. |
| **B — layout** | ~1,460 | `Layout/` | Portable logic **that nonetheless talks to CoreText metrics**. The solver, the bisection autoscale and the spacing rules are arithmetic; they depend on five numbers CoreText gives today. It is ported after the metrics contract is fixed (§4). |
| **C — SVG** | ~710 | `Engines/SVGImage`, `SVGParsing`, `SVGPathParser` | A hand-written SVG parser and rasteriser. Portable as they are, or removable by adopting `usvg` (§5). Decision open. |
| **D — text** | ~670 | `Text/AttributedBuilder`, `TextBlock`, `FontResolver` | **A rewrite.** Shaping, line breaking, metrics, font resolution. The heart of the risk. |
| **E — render** | ~730 | `Render/PDFRenderer`, `ImageLoader`, `ImageFilters` | **A rewrite**, plus new work that does not exist in the repo today (font subsetting, §6.3). |
| **F — JS engines** | ~300 | `Engines/HighlightEngine`, `MathEngine` | Replacing `JSContext` with a portable JS engine. Contained risk, known unknowns. |
| **G — CLI and tests** | ~1,170 | `DeckPerfectCLI`, `DeckPerfectTests` | `clap` and `cargo test`. Mechanical, but the 85 tests have to be rewritten because they are the safety net for everything else. |

---

## 2. The discovery that makes the project migratable

The code is decoupled far better than the inventory above would suggest. **The
whole layout engine talks to CoreText through a single 176-line class:
`TextBlock`.**

`Layout/` builds 13 `TextBlock`s and reads five metrics off them:

```
size                 the footprint of the block
topToCapHeight       from the top edge to the cap-height of the first line
topToFirstBaseline   from the top edge to the baseline of the first line
topToLastBaseline    from the top edge to the baseline of the last line
bottomUnusedSpace    descender + leading below the last baseline
```

plus `draw(in:topLeft:canvasHeight:)` and the `drawnLinks` list. That is the whole
interface between typography and layout. The optical baseline→cap-height spacing,
which is the distinctive mechanism of the engine, is **defined over those five
quantities**, not over Apple APIs.

The only direct leaks are five, all in `NodeBuilder.swift`:

| Line | Call | Rust substitute |
|---|---|---|
| 404-405 | `CTFontGetSize`, `CTFontGetXHeight` | `skrifa` / `ttf-parser`: the `OS/2` table |
| 459-461 | `CTLineCreateWithAttributedString` + `CTLineGetTypographicBounds` | measuring a single line — the same API as the layout |
| 473-481 | rescaling the fonts in the attributed string for the autoscale | becomes a field of the model, not a mutation of attributes |
| 525 | `kCTForegroundColorAttributeName` | an attribute of our own model |

**Practical consequence:** the rewrite of the hard layer is bounded. If the new
Rust `TextBlock` returns the same five metrics, the 1,460 lines of `Layout/` carry
over as arithmetic, without rethinking the solver.

This is also why the migration can be done **in two verifiable stages** rather than
as a big bang (§8).

---

## 3. What «cross-platform» has to mean

Before the stack, three choices that change the estimate. There is a
recommendation for each; they are the only decisions that ask for an explicit
confirmation before starting.

### 3.1 A single pure backend, or a backend per platform?

| Option | Pros | Cons |
|---|---|---|
| **Pure Rust, a single backend** ✅ | One behaviour only, trivial cross-compilation (`cargo build --target …`), the same CI everywhere, no `cfg(target_os)` in the logic | The PDF on macOS **will not be identical** to today's |
| Rust + CoreText on macOS, portable elsewhere | On macOS the result stays bit-identical | Two layout engines to keep aligned forever, two classes of bug, twice the tests. The worst of both worlds |

**Decided: pure Rust.** The second approach looks prudent and instead doubles the
cost of every future change to the layout.

The choice is consistent with the «within threshold» fidelity of §3.2: a soft
requirement is satisfied with a single backend, by measuring the deviation. Only a
*hard* requirement would have imposed two backends — and in that case the right
answer was not «two backends», it was not to migrate.

### 3.2 What is the oracle of correctness?

Today the reference is the documented behaviour in `README.md` and
`AUTHORING.md`. After the migration there are two references, and they must be
ordered:

1. **The documented behaviour** — it stays the oracle of features and output
2. **The current Swift `deckperfect`** — the non-regression oracle during the migration

**Decided: fidelity as a soft requirement, within a measured threshold.** The
current Swift is frozen as a differential oracle (§8), but it is not the yardstick
of correctness: a node that moves is acceptable, a node that moves *away from the
documented behaviour* is not.

This choice has an operational consequence that must be honoured: **the threshold
must be defined, in writing and with numbers, before phase 3 opens** — not
negotiated slide by slide when the results are not to our liking. The proposal has
three levels, to be fixed in phase 1:

| Level | Metric | Proposed threshold |
|---|---|---|
| Node | deviation of origin and size against the Swift | ≤ 2 pt at the 95th percentile, ≤ 6 pt at the maximum |
| Slide | SSIM between the two PDFs rasterised at 150 dpi | ≥ 0.98 |
| Deck | slides breaching either threshold | ≤ 5% of the corpus, each examined and justified |

Slides that breach are not automatically bugs: they must be compared **against the
documented behaviour**, and if the Rust is closer to it than the Swift, the Rust wins and the
oracle is updated. It is the only way to avoid replicating the defects of the port
in Rust as well.

### 3.3 How far does the scope widen?

The migration opens three doors that are closed today. They must be decided
**now**, because they change the architecture, not **later**, when they cost a
second rewrite:

- **Raster output (PNG/JPEG per slide).** Nearly free if the renderer is born
  behind a `Canvas` trait with two backends. Very expensive if added afterwards.
  **Recommended: yes**, it is needed for the visual tests anyway (§8).
- **WASM / browser.** Realistic for the parser, the theme and the layout.
  Problematic for the JS engines (JS inside JS) and for enumerating system fonts.
  **Recommended: keep it as a design constraint** (no I/O in the core), not as a
  goal for v1.
- **A public library beyond the CLI.** The code is already split into
  `DeckPerfect` + `DeckPerfectCLI`. **Recommended: keep the split**
  (`deckperfect-core` + `deckperfect-cli`) and do not publish the API until the
  layout is stable.

---

## 4. The metrics contract

Before writing a line of Rust, it must be put in writing what the new `TextBlock`
has to return, because it is the specification everything else will be measured
against. In Rust it becomes a trait:

```
trait TextMeasure {
    fn size(&self) -> Size;
    fn top_to_cap_height(&self) -> f32;
    fn top_to_first_baseline(&self) -> f32;
    fn top_to_last_baseline(&self) -> f32;
    fn bottom_unused_space(&self) -> f32;
    fn links(&self) -> &[LinkBox];
}
```

Three details of the current code are **typographic decisions disguised as
implementation details**. They must be carried over knowingly, because the layout
is calibrated on them:

1. **The `+ 1` in `TextBlock.measure()`** — `ceil(suggested.height) + 1`. A margin
   against the downward rounding of `CTFramesetter`. With another engine the
   rounding is different: the `+1` must not be copied, it must be **recalibrated**.
2. **The `ascent * 0.72` fallback** when the cap-height cannot be read. It stays
   valid: it is an estimate, not an API.
3. **`CTFramesetterSuggestFrameSizeWithConstraints`** — measuring and laying out
   are two distinct calls on the same framesetter. In Rust it is better to have
   **a single layout, reused**: faster, and with no risk of the measurement and the
   drawing drifting apart.

---

## 5. Proposed Rust stack

| Role | Crate | Replaces | Notes |
|---|---|---|---|
| Writing the PDF | **`krilla`** | `CGContext(url:mediaBox:info:)` | High level over `pdf-writer`. Fills, strokes, gradients, glyphs, images. **It subsets CFF and TTF fonts** and supports **annotations, links and named destinations** — exactly the two uses of the project |
| PDF escape hatch | `pdf-writer` | — | Underneath `krilla`. To be used only if a construct `krilla` does not expose is needed |
| Text layout | **`parley`** | `CTFramesetter`, `CTFrame`, `CTLine` | Rich text layout: glyph positioning, line breaking, runs with different styles. Shaping through **HarfRust**, Unicode properties through ICU4X. It supports **inline boxes**, that is, the slot for `$$…$$` formulas |
| Alternative | `cosmic-text` | same | More «batteries included», aimed at editors. `parley` suits a bespoke layout engine better |
| Shaping | **HarfRust** (through `parley`) | the shaping inside CoreText | A Rust port of HarfBuzz, successor to `rustybuzz` |
| Font metrics | **`skrifa`** | `CTFontGetCapHeight`, `GetXHeight`, `GetSize` | Fontations. It reads `OS/2`, `hhea`, `head` straight from the file: the cap-height comes **from the font**, not from the system |
| Font catalogue | **`fontique`** (with `parley`) or `fontdb` | `CTFontDescriptorCreateMatchingFontDescriptor` | Enumeration, matching by family/weight/italic, a fallback chain |
| Image decoding | **`image`** | `CGImageSourceCreateWithURL` | PNG, JPEG, GIF, WebP, TIFF. More formats than ImageIO on Linux |
| JPEG re-encoding | `image` (`jpeg-encoder`) | `CGImageDestination` + `public.jpeg` | Needed to keep the PDF light: `DCTDecode`, as the original does |
| Image filters | **to be written**, over `image` | **CoreImage** | No equivalent. §6.4 |
| SVG | **`usvg`** (+ `resvg`) | `SVGImage`/`SVGParsing`/`SVGPathParser` | Option A: replace the 710 hand-written lines. Option B: port them. §6.5 |
| JavaScript engine | **`rquickjs`** | `JavaScriptCore` | QuickJS bindings. MathJax and highlight.js are pure JS with no DOM — which is already how they run in `JSContext` today |
| JS alternative | `boa_engine` | same | Pure Rust, no C to compile. Slower: worth considering if the C toolchain is a nuisance in CI |
| Highlighting | *(possibly)* `syntect` | highlight.js | See §6.6: **not recommended** |
| CLI | **`clap`** (derive) | `CommandParser` (231 lines) | The `Options/` module shrinks a lot |
| Errors | `thiserror` + `anyhow` | `RenderError` | `thiserror` in the core, `anyhow` in the CLI |
| Rasterisation | `tiny-skia` | `CGContext` bitmap | A raster backend for the visual tests and for PNG output (§3.3) |
| Snapshot tests | `insta` | — | For the model and the layout |
| Visual diff | `image-compare` or SSIM of our own | — | For the rendered PDF (§8) |

All these crates are pure Rust or carry a single optional C dependency (QuickJS).
Cross-compilation stays `cargo build --target …` with no third-party SDK.

---

## 6. The seven places where the work is real

### 6.1 Line breaking — risk number one

CoreText uses a proprietary, undocumented line-breaking algorithm. `parley` uses
UAX #14 through ICU4X. They are **close but not identical**: on a paragraph a few
lines long, one will break at a different point.

Cascading consequences: the number of lines changes, the height of the block
changes, the outcome of the bisection autoscale changes, the slide changes.

**It cannot be worked around and must not be underestimated.** It is handled like
this:

- budget for it from the start: the Rust PDF **will not** overlay the Swift one
- measure the difference over a corpus (`Examples/` plus real material) and
  catalogue the cases, instead of discovering them by sampling
- use as the acceptance criterion «equal to the original within N points», not
  «equal to the Swift»

### 6.2 Font resolution — the model must be rethought, not translated

`FontResolver` has a four-stage chain: `--substitute-font` → exact name → free
family from `OpenFontCatalog` → system fallbacks → system font. The first three
are portable. **The last two are not.**

The `systemFallbacks` of the catalogue are names of macOS fonts (Helvetica, the
Apple system fonts). On Linux they do not exist; on Windows they do not either.
And `CTFontCreateUIFontForLanguage(.system, …)` has no equivalent: **on a minimal
Linux there may be no font installed at all**.

Four roads, in order of robustness:

| Strategy | Result | Binary weight |
|---|---|---|
| **Embed a fallback font** ✅ **decided** | `deckperfect` **never fails**, on any machine | +1.5–2 MB |
| Embed all 43 free families | Identical output everywhere, zero installation | +40–80 MB: too much for a CLI |
| A fallback chain per platform | «Native» output everywhere | Two lists to maintain, and no guarantee on Linux |
| Fail when the font is missing | Honest | Unusable in CI and in containers |

**Decided: an embedded font**, as the last stage of the chain, *below* the
platform fallbacks. The final order becomes:

```
--substitute-font → exact name → OpenFontCatalog → platform fallbacks → EMBEDDED
```

**One font is not enough.** Code blocks are a central feature and ask for a
monospace: a proportional fallback would make them illegible. Two families are
needed:

| Role | Family | Cuts | Licence | Weight |
|---|---|---|---|---|
| Proportional | **Inter** | regular, italic, bold, bold-italic | OFL-1.1 | ~1–1.4 MB |
| Monospaced | **IBM Plex Mono** | regular, bold | OFL-1.1 | ~0.4 MB |

Both are **already in the catalogue** (`OpenFontCatalog.entries`), with their
licence and source verified in the catalogue: embedding them opens no
new enquiry. Equivalent alternatives on the licence side, if the aesthetics are
preferred: Source Sans 3 + Source Code Pro, or Fira Sans + Fira Mono.

To verify in phase 0: if the **variable** versions survive `krilla`'s subsetting
while keeping their axes, about half the weight is saved; otherwise the static
cuts get embedded.

`Scripts/fetch-open-fonts.sh` must be generalised: today it installs into
`~/Library/Fonts`, and the `~/.local/share/fonts` equivalent with `fc-cache -f` is
needed. `--fonts` needs revisiting too: its output today describes a macOS state,
and it now has to say *when it is using the embedded fallback* — or the silence
makes a degraded output look deliberate.

### 6.3 Embedding fonts in the PDF — work that does not exist today

This is **the easiest item to forget in the estimate**. `CGContext` does it by
itself: it embeds and subsets the fonts used without the code saying anything.
There is not a line in the repo on the subject, because none was needed.

In Rust it has to be done explicitly: collect the glyphs used, build the subset,
write the descriptors, handle the CID encoding for fonts with more than 255
glyphs, map `ToUnicode` so that the text of the PDF stays selectable and
searchable.

**`krilla` covers this work** — it is one of the main reasons to prefer it to
`printpdf` or to bare `lopdf`. It still has to be verified early, with a
prototype, because a PDF with the wrong fonts is unusable and the problem shows up
late.

To verify in the same prototype: **being able to embed an already-encoded JPEG
without re-encoding it**. Today `ImageLoader.compressed()` recompresses at quality
0.86 and lets CoreGraphics embed the result as `DCTDecode`. If `krilla`
re-encodes, quality is lost at every pass.

### 6.4 Image filters — the longest and least certain rewrite

`ImageFilters.swift` is the module with the most accumulated value in the project:
the constants are **measured**, not estimated. That work is not lost — the
constants stay valid.
What is lost is the infrastructure that applies them.

They must be reimplemented by hand, over pixel buffers:

| CoreImage filter | Difficulty | Note |
|---|---|---|
| `CIColorControls` (saturation, contrast, brightness) | trivial | known, documented formula |
| `CIExposureAdjust`, `CISepiaTone`, `CIColorInvert` | trivial | fixed matrices |
| `CIColorMatrix`, `CIFalseColor` | trivial | linear interpolation over luminance |
| `CIGaussianBlur` | medium | separable blur; mind the `clampedToExtent()` at the edges |
| `CIVignette` | medium | radial falloff: Apple's exact curve must be recovered by comparison |
| `CIPixellate` | medium | block average, with the centre as the origin |
| `CISharpenLuminance` | medium | unsharp mask over luminance only |
| `CILanczosScaleTransform` | medium | `image` has Lanczos3; the kernel may not coincide |
| `CIDotScreen` | **high** | a dot halftone with angle, pitch and sharpness. No equivalent: to be written from the formula |
| `CIPhotoEffectNoir` / `Chrome` / `Fade` | **very high** | **proprietary Apple LUTs.** Not exactly reproducible |

**Decided: approximate with hand-written curves and declare the difference.**
They are three optional alt-text modifiers: they are not worth blocking the
project. Estimated cost: 2–3 days inside phase 5.

The method: apply the three filters on macOS to a palette of known samples
(greyscale, primaries, skin tones, sky), derive the per-channel curves, and
calibrate by visual comparison until the difference is under the threshold of
§3.2. `noir` is the simplest (desaturation plus a contrast curve); `fade` and
`chrome` ask for more work on the highlights.

**Mandatory:** a line in `README.md` declaring the three presets as
*approximated*, not *identical*. The credibility of the project rests on that
distinction.

The option of **extracting the LUTs** by applying the filters to an identity cube
on macOS and embedding the tables stays open for after v1: it would give exact
fidelity, but it has to be checked on the licence side first. It is not in the
plan.

Performance must be budgeted for as well: today `CIContext` uses the GPU
(`useSoftwareRenderer: false`). In Rust it will be the CPU. On a 4,000 px photo
with a Gaussian blur the difference shows. Mitigations: resize *before* filtering
(the code already does, through `maximumOversampling`) and parallelise with
`rayon`.

### 6.5 SVG — port or replace

710 lines of hand-written SVG parser and rasteriser, with two very different
users:

- the **MathJax** output: `<defs>`, `<path>`, `<use>`. A narrow, predictable subset
- the **user's SVGs** (`![](diagram.svg)`): arbitrary

| | Port the 710 lines | Adopt `usvg` + `resvg` |
|---|---|---|
| Work | ~1 week, mechanical | ~2 days of integration |
| Code to maintain | 710 lines | ~0 |
| SVG coverage | today's | far wider |
| Risk | no surprises | `usvg` normalises: the MathJax output must be re-verified |
| Quality on MathJax | known, it works | to be verified |

**Recommendation: `usvg`**, with a non-regression test dedicated to the formulas.
On top of that: `usvg` keeps the paths, so the formulas can enter the PDF **as
vectors** instead of being rasterised at 2,560 px as they are today
(`ImageLoader.rasterize`). It is an improvement in quality, not only a
replacement.

### 6.6 JavaScript engines — keep them

The temptation is to replace highlight.js with `syntect`, which is native Rust.
**Not advised**: highlight.js gives 194 languages and 75 themes, and the output
depends on it. `syntect` uses the Sublime
grammars: different languages, different scopes, different themes. Compatibility
would be thrown away to save a dependency.

With `rquickjs` little changes against today: the `EngineResources` mechanism
(looking for the bundles in `--engines`, `DECKPERFECT_ENGINES`, next to the
executable) stays identical. Two points to verify:

- **MathJax on QuickJS.** It runs in `JSContext` with no DOM, so it uses no browser
  API. QuickJS covers ES2023. Low risk but **to be tried first**: if it fails, the
  alternative is `boa` or, in extremis, V8 — which however weighs tens of MB
- **The C toolchain.** QuickJS is compiled from source. With Windows out of v1
  (§3.3) the worry goes away: `cc` is present everywhere on macOS and Linux. `boa`
  stays the alternative should Windows be reopened

### 6.7 Text, strings and Unicode

Two systematic frictions, small but spread over all the class A code:

- Swift indexes by `Character` (grapheme), Rust by UTF-8 byte. The Markdown parser
  and `InlineParser` feel it: the scans must be reworked with `char_indices()`, and
  where the grapheme is what counts (emoji, combining accents)
  `unicode-segmentation` is needed
- `NSAttributedString` does not exist. A model of attributed text of our own is
  needed: a string plus ranges with styles. It is modest work and **it is worth
  doing right away**, because it is the type that crosses `Text/`, `Layout/` and
  `Render/`

---

## 7. Where the PDF will change

An honest list of what will not be identical. It serves to decide the acceptance
criterion **before** writing code, not to argue about it afterwards.

| Area | Expected difference | Severity |
|---|---|---|
| Line break points | Some lines will break elsewhere | **High** — cascading onto the autoscale |
| Glyph positioning | HarfRust vs CoreText: fractions of a point | Low |
| Kerning and ligatures | Both read `GPOS`/`GSUB`, with different heuristics on the defaults | Low |
| `CIPhotoEffect` ×3 | Not exactly reproducible | Medium, bounded |
| `CIDotScreen` (the `zurich` theme) | To be rewritten, to be calibrated by comparison | Medium |
| Gaussian blur | Slightly different sigma and edge treatment | Low |
| PDF weight | Depends on the subsetting and the JPEG path | To be verified early |
| Formulas | From raster to **vector**: they improve | Positive |
| System fonts | Different fallbacks outside macOS | ~~High~~ → **Low**: the embedded font (§6.2) bounds the worst case |

---

## 8. Verification strategy

The project has 85 tests and a hand-written mini-harness because «the environment
only has the Command Line Tools». In Rust the problem disappears: `cargo test` is
in the language and `Harness.swift` is not ported — it is thrown away.

**Three levels, from the bottom.**

1. **Unit (`cargo test` + `insta`).** Almost all of the current 85 tests translate.
   They are the safety net of the whole of class A: they must be ported **at the
   start**, not at the end.
2. **Differential on the model.** Before rendering anything, have both
   implementations emit the **layout as JSON** (nodes, origins, sizes, metrics) and
   compare it over a corpus. It isolates the typographic deviations from the noise
   of rasterisation, and it says *which* node is out of place instead of saying
   «the page is different».
   *It requires a small addition to the current Swift: a `--dump-layout`. A day of
   work that pays for itself across the whole migration.*
3. **Differential on the visuals.** Rasterise both PDFs (`pdftoppm` or the
   `tiny-skia` backend) and compare with SSIM. A per-slide threshold, and an HTML
   gallery of the differences. It catches what the JSON does not see: colours,
   filters, images, SVG.

**Corpus:** `Examples/` (`showcase.md`, `filters.md`, `media.md`, `demo.md`) is a
starting point, not enough. It must be extended with real presentations, paying
attention to the three bundled themes × their variants, to dense slides (where the
autoscale bites), to wide tables and to long code blocks.

**CI:** a matrix over **macOS and Linux × x86_64 and aarch64** — four targets —
from day one. The value of the migration lies exactly there; discovering in month
five that aarch64 does not compile voids the plan.

Windows is out of v1, but **must not be made impossible**: no `#[cfg(unix)]` in
the logic, no hand-written `/` in paths, `PathBuf` everywhere. It costs nothing
now, it would cost weeks later.

---

## 9. Phased plan

Every phase closes with something verifiable. The estimates are for **one person
experienced in both Rust and digital typography**; anyone having to learn one of
the two goes beyond the upper bound.

### Phase 0 — De-risking prototypes · 1–2 weeks

**Before committing.** Three unknowns that can change the stack, each a throwaway
program of a few hundred lines:

1. `krilla`: a one-page PDF with text in an embedded, subsetted font, an embedded
   JPEG with no re-encoding, an external link and a named destination. In the same
   prototype: does Inter **variable** survive subsetting? **Verifies §6.3 and §6.2**
2. `rquickjs` + MathJax: one TeX formula → SVG. **Verifies §6.6**
3. `parley` + `skrifa`: one paragraph laid out, with the five metrics of §4
   compared against the Swift on the same text and the same font. **Measures §6.1
   right away**

> **If one of the three fails, the following phases must be replanned.** That is
> the reason this phase exists.

### Phase 1 — Comparison infrastructure · 1–2 weeks

`--dump-layout` on the current Swift. The corpus. JSON and visual diff scripts. The
skeleton of the Cargo workspace (`deckperfect-core` + `deckperfect-cli`), a matrix
CI compiling a «hello world» on **four targets**.

**An additional deliverable, for decision §3.2:** the three acceptance thresholds
fixed in writing and *already computed on the Swift against itself*, so that the
background noise of the measuring tools is known before using them as a judge.

### Phase 2 — Class A: pure logic · 4–6 weeks

Markdown, model, options, themes, catalogues. **With the tests ported as you go**,
not afterwards. At the end: `deckperfect --dump-model` in Rust produces the same
tree as the Swift over the whole corpus. Not a pixel yet, and 43% of the code is
migrated.

### Phase 3 — Text · 4–6 weeks · *the critical phase*

`TextMeasure`, the font catalogue and resolution, the attributed text model, layout
with `parley`. It closes when the five metrics are within tolerance over the whole
corpus — **and when it has been decided what to do where they are not**.

### Phase 4 — Layout · 2–3 weeks

Porting `Layout/`. Arithmetic, over a contract that is by now fixed. It closes with
the JSON layout diff green.

### Phase 5 — Render · 4–6 weeks

PDF with `krilla`, image loading, SVG through `usvg`, **and the filters**. The
filters are half of this phase on their own; the rest is already prototyped in
phase 0. It closes with the visual diff inside the threshold of §3.2 — the three
approximated `CIPhotoEffect`s and the line in `README.md` included.

### Phase 6 — CLI, engines, polish · 2–3 weeks

`clap`, `rquickjs` in production, warning messages, `--fonts` rethought (it must
say when it is using the embedded fallback), the font scripts for macOS and Linux,
documentation.

### Phase 7 — Closing · 2–3 weeks

Performance (`rayon` over the filters and the slides), binary size, packaging
(Homebrew, `.deb`, a container image, GitHub releases), updating
`README.md` with the accepted differences of §7.

### Total

**20–30 person-weeks.** With the chosen setup — **one person, no tight deadline** —
that is **5–7 calendar months**, phases in sequence.

Windows out of v1 takes 3–4 weeks off the original estimate; the acceptance
threshold of §3.2 adds about one back in phase 1. The total stays within the range.

> The estimate **excludes** the search for new filter constants: it assumes the
> constants in `ImageFilters.swift` stay valid. It includes
> rewriting the 85 tests and approximating the three `CIPhotoEffect`s.

**The advantage of the one-person, no-deadline setup is that phase 0 really
counts.** If one of the three prototypes fails, there is no calendar forcing you to
proceed anyway with the wrong stack: you replan. It is the moment when this plan
can be disproved at the cost of two weeks instead of five months — and it should be
used that way.

---

## 10. What not to migrate

- **`Harness.swift`** — it existed only because XCTest was not available
- **`CodeHighlighter.swift`** (131 lines, the hand-written highlighter) — **to
  reconsider**, not to discard out of hand. It serves as the fallback when the
  highlight.js bundle is missing. If highlight.js is embedded in the binary it
  stops being needed; otherwise it is ported
- **`--no-open-fonts`** — it was born to check which fonts are really needed,
  relying on the macOS system font floor. With the embedded fallback (§6.2) its
  meaning changes: not «no substitutes» but «skip the catalogue», and the result
  will be Inter for everything. It must be renamed or documented, not left
  ambiguous

---

## 11. Decisions taken

The five directional questions have been closed. The document is already written
accordingly; this section summarises them and says what each one constrains.

| # | Question | Decision | Constrains |
|---|---|---|---|
| 1 | Fidelity to the current macOS PDF | **A soft requirement, within a measured threshold** | §3.1 (a single backend), §3.2 (three thresholds to fix in phase 1), §8 |
| 2 | Platforms for v1 | **macOS + Linux**, x86_64 and aarch64 — 4 targets | §6.2, §6.6, §8 (CI matrix), §9 (−3/4 weeks) |
| 3 | Fallback font | **Embedded**: Inter (4 cuts) + IBM Plex Mono (2 cuts), OFL-1.1, already in the catalogue | §6.2, §7 (risk from High to Low), §10 |
| 4 | The three `CIPhotoEffect`s | **Approximate and declare** in `README.md` | §6.4, §9 phase 5 |
| 5 | Time and resources | **One person, no tight deadline** → 5–7 months, phases in sequence | §9 |

### The three consequences not to lose sight of

1. **The threshold of §3.2 must be written in phase 1, not in phase 3.** It is the
   only antidote to negotiating it slide by slide when the results are not to our
   liking. Phase 1 delivers it already calibrated against the noise of the tools.
2. **Windows is out, but must not be made impossible.** `PathBuf` everywhere, no
   `cfg(unix)` in the logic. It costs nothing now.
3. **Phase 0 has a veto.** With no deadline forcing a march forward, two weeks of
   prototypes can still change the stack or stop the project. It is the point of
   maximum informational value per unit of cost in the whole plan.

### Still open (execution decisions, not directional ones)

They do not block the start: they close when the corresponding phase meets them.

- **§3.3 — the raster backend and PNG output.** Recommended yes, because it is
  needed for the visual tests anyway. To confirm by phase 5
- **§6.5 — SVG: `usvg` or porting the 710 lines.** `usvg` recommended, with the
  advantage of vector formulas instead of rasterised ones. To confirm in phase 5,
  after the non-regression test on MathJax
- **§10 — `CodeHighlighter`**, the 131-line hand-written highlighter: it is carried
  over as a fallback, or it lapses if highlight.js is embedded in the binary. To
  decide in phase 6
- **§6.3 — the JPEG path.** If `krilla` cannot embed an already-encoded JPEG
  without re-encoding it, a plan B is needed. Phase 0 will tell

## Appendix — Module by module map

| Swift | Lines | Rust | Class |
|---|---:|---|---|
| `Markdown/InlineParser` | 308 | `markdown::inline` | A |
| `Markdown/BlockParser` | 372 | `markdown::block` | A |
| `Markdown/DeckParser` | 280 | `markdown::deck` | A |
| `Markdown/Inline` + `Block` | 318 | `markdown::ast` | A |
| `Model/Slide` | 191 | `model` | A |
| `Options/Options` | 231 | `options` + `clap` in the CLI | A |
| `Theme/ThemeLoader` | 258 | `theme::loader` (`serde_json`) | A |
| `Theme/StylesheetResolver` | 189 | `theme::cascade` | A |
| `Theme/BuiltInThemes` + `ThemeDocument` + `Stylesheet` + `StyleRole` + `ColorValue` | 665 | `theme::*` | A |
| `Text/OpenFontCatalog` | 304 | `text::catalog` | A |
| `Text/EmojiShortcodes` | 175 | `text::emoji` | A |
| `Text/CodeHighlighter` | 131 | `text::highlight_fallback` | A (§10) |
| `Engines/HighlightTheme` | 143 | `engines::highlight_theme` | A |
| `Engines/EngineResources` | 96 | `engines::resources` | A (§10) |
| `DeckPerfect.swift` | 106 | `lib.rs` | A |
| `Layout/NodeBuilder` | 539 | `layout::builder` | B |
| `Layout/SlideLayout` | 399 | `layout::solver` | B |
| `Layout/SlideNode` | 387 | `layout::node` | B |
| `Layout/LayoutDescriptors` | 138 | `layout::spacing` | B |
| `Engines/SVGImage` + `SVGParsing` + `SVGPathParser` | 712 | `usvg` (§6.5) | C |
| `Text/AttributedBuilder` | 301 | `text::attributed` + `parley` | D |
| `Text/FontResolver` | 192 | `text::fonts` (`fontique` + `skrifa`) | D |
| `Text/TextBlock` | 176 | `text::block` (`parley`) | D |
| `Render/ImageFilters` | 313 | `render::filters` **to be written** | E |
| `Render/PDFRenderer` | 248 | `render::pdf` (`krilla`) | E |
| `Render/ImageLoader` | 170 | `render::images` (`image`) | E |
| `Engines/HighlightEngine` | 218 | `engines::highlight` (`rquickjs`) | F |
| `Engines/MathEngine` | 84 | `engines::math` (`rquickjs`) | F |
| `DeckPerfectCLI/main` | 215 | `deckperfect-cli` (`clap`) | G |
| `DeckPerfectTests/main` | 870 | `tests/` | G |
| `DeckPerfectTests/Harness` | 83 | — *removed* | G |
