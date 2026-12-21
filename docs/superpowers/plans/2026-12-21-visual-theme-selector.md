# Visual theme selector Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Choose a theme by looking at the user's own deck in every theme and variant — in a native window from the CLI, as a labelled grid image over MCP — and write the choice into the Markdown as `theme: Name, n`.

**Architecture:** A shared library folder `Sources/DeckPerfect/ThemePicker/` holds the sample-slide choice, a preview renderer over `SlideRasterizer`, a contact-sheet composer and a pure directive writer. The CLI wraps them in an AppKit window (`--choose-theme`); the MCP server wraps them in `preview_themes` and `set_document_theme`.

**Tech Stack:** Swift 5.9, macOS 13+, AppKit, CoreGraphics, CoreText, ImageIO, CryptoKit. No third-party dependency.

**Spec:** `docs/superpowers/specs/2026-12-21-visual-theme-selector-design.md`

## Global Constraints

- No third-party dependency; system frameworks only.
- Tests are the executable `swift run deckperfect-tests` with `TestRunner` (`t.test`, `t.equal`, `t.isTrue`); new suites are `func runXxxTests(_ t: TestRunner)` called from `Sources/DeckPerfectTests/main.swift`.
- All rendering on the main thread (WebKit engines).
- MCP stdout carries protocol messages only.
- Labels equal what is written: label `"\(directiveName) \(variant)"`, directive `"theme: \(directiveName), \(variant)"`, variant 1-based and always written.
- Writing touches only the leading metadata; every other byte is preserved; atomic replace; refuses on revision mismatch.
- `slideNumber` arguments are 1-based (as `render_slide`); internal slide indices are 0-based.

## Review Focus

1. A deck whose first line is a `---` frontmatter with Obsidian properties and no `theme:` → the line goes inside the frontmatter before the closing `---`, and the properties survive. (Task 3 test `inserts into frontmatter`.)
2. CRLF files and files without a final newline → endings and the missing final newline preserved. (Task 3 tests `keeps CRLF`, `keeps missing final newline`.)
3. A deck with no metadata that starts straight with `# Title` → `theme:` line plus a blank line inserted, the title still slide 1's header. (Task 3 test `inserts at top with blank line`.)
4. The file changes on disk between preview and write → write refused, file untouched. (Task 3 test `refuses on revision mismatch`; Task 6 test `set_document_theme revision mismatch`.)
5. A one-slide deck or `slideNumbers` out of range → one sample / `SLIDE_NOT_FOUND`, never a crash. (Task 4 test `one-slide deck`; Task 6 test `preview_themes bad slide`.)

---

### Task 1: Bundled themes in the MCP library

`ThemeLibrary.builtIns` lists only plain, dark and ink; Zodiak, Folio, Signal and Rally are missing over MCP.

**Files:**
- Modify: `Sources/DeckPerfect/MCP/ThemeLibrary.swift:49-56`
- Test: `Sources/DeckPerfectTests/MCPServerTests.swift`

**Interfaces:**
- Produces: `ThemeLibrary.builtIns` returns one `Entry` per `BuiltInThemes.names`, in that order, `id` = the name.

- [ ] **Step 1:** Test `list_themes includes every bundled theme`: open no document, call `list_themes`; assert the first seven `themes[].themeID` equal `["plain","dark","ink","zodiak","folio","signal","rally"]`.
- [ ] **Step 2:** Run `swift run deckperfect-tests 2>&1 | tail -30` — FAIL.
- [ ] **Step 3:** Build `builtIns` from `BuiltInThemes.names` via `BuiltInThemes.theme(named:)` (needs the JSON source too: add `static func source(named:) -> String?` in `BuiltInThemes.swift` switching over the seven static vars, and use it in both places).
- [ ] **Step 4:** Run tests — all PASS (fix any existing test that counted three bundled themes).
- [ ] **Step 5:** Commit `fix(mcp): list every bundled theme in the library`.

### Task 2: Parser records where the theme directive lives

**Files:**
- Modify: `Sources/DeckPerfect/Model/Slide.swift` (`SlideDeck`), `Sources/DeckPerfect/Markdown/DeckParser.swift:15-70`
- Test: `Sources/DeckPerfectTests/ThemePickerTests.swift` (new, `runThemePickerTests`)

**Interfaces:**
- Produces:
  ```swift
  public struct DeckPreamble: Equatable {
      public var plainThemeLines: [Int] = []   // 0-based line indices of plain `theme:` commands
      public var yamlThemeLines: [Int] = []    // 0-based indices of column-0 `theme:` keys in the frontmatter
      public var frontmatter: ClosedRange<Int>? // opening...closing `---`
      public var end: Int = 0                  // first line after the leading metadata
  }
  SlideDeck.preamble: DeckPreamble   // default DeckPreamble()
  ```
  Line indices are of `strippingComments(source)` split on `.newlines`, which keeps one line per source line.

- [ ] **Step 1:** Tests: `preamble plain` (`"theme: Dark, 2\nfooter: x\n\n# T"` → plain `[0]`, end 3); `preamble yaml` (`"---\ntitle: a\ntheme: Folio\n---\n\n# T"` → yaml `[2]`, frontmatter `0...3`); `preamble both` (plain after frontmatter → both recorded); `preamble none` (`"# T"` → all empty, end 0).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** In the preamble loop record `cursor` when a plain command's key is `theme`; on `.settings(…, closing:)` record `cursor...closing` and scan `allLines[cursor+1..<closing]` for lines matching `^theme\s*:` (column 0, case-insensitive). Store `cursor` after the loop as `end`.
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat(parser): record the position of the theme directive`.

### Task 3: ThemeDirectiveWriter

**Files:**
- Create: `Sources/DeckPerfect/ThemePicker/ThemeDirectiveWriter.swift`
- Test: `Sources/DeckPerfectTests/ThemePickerTests.swift`

**Interfaces:**
- Consumes: `SlideDeck.preamble` (Task 2).
- Produces:
  ```swift
  public enum ThemeDirectiveWriter {
      public enum Location: String { case replacedPlain = "plain", replacedFrontmatter = "frontmatter",
                                     insertedFrontmatter = "frontmatter-inserted", insertedTop = "inserted" }
      public struct Result { public var source: String; public var line: String; public var location: Location }
      public struct Failure: Error, CustomStringConvertible { public var code: String; public var description: String }
      public static func rewrite(_ source: String, name: String, variant: Int) throws -> Result
      public static func revision(of data: Data) -> String          // SHA-256 hex
      /// Reads the file, checks `expectedRevision` (if given), rewrites, writes atomically. Returns the result and the new revision.
      public static func write(to url: URL, name: String, variant: Int,
                               expectedRevision: String?) throws -> (Result, revision: String)
  }
  ```
  Failure codes: `REVISION_MISMATCH`, `COMMENTED_DIRECTIVE`, `VERIFICATION_FAILED`, `INVALID_NAME` (name empty or contains `,` or newline), `UNREADABLE`.

Rules (spec, "Directive writer"): the line written is `theme: <name>, <variant>`. Plain lines exist → replace the last, delete other plain and yaml theme lines. Else yaml lines → replace the last, delete the others. Else frontmatter → insert before its closing line. Else insert at line 0, followed by an empty line when `preamble.end == 0` (no metadata). If a line to replace or delete differs between the original and the comment-stripped text → `COMMENTED_DIRECTIVE`. Each line keeps its `\r`; inserted lines take `\r\n` when the first line ends with `\r`. The final newline (or its absence) is preserved. Verify by re-parsing: `themeName` must equal `name` and `themeVariant` equal `variant`, else `VERIFICATION_FAILED`.

- [ ] **Step 1:** Tests, each asserting the exact output string:
  - `replaces plain`: `"theme: Dark, 2\n\n# T\n"` → `"theme: Folio, 3\n\n# T\n"`.
  - `replaces yaml`: `"---\ntags: [a]\ntheme: Dark\n---\n\n# T\n"` → `"---\ntags: [a]\ntheme: Folio, 3\n---\n\n# T\n"`.
  - `plain wins and duplicates go`: `"---\ntheme: Ink\n---\ntheme: Dark\ntheme: Plain, 2\n\n# T\n"` → `"---\n---\ntheme: Folio, 3\n\n# T\n"` (last plain replaced, the other plain and the yaml one deleted).
  - `inserts into frontmatter`: `"---\naliases: [x]\n---\n\n# T\n"` → `"---\naliases: [x]\ntheme: Folio, 3\n---\n\n# T\n"`.
  - `inserts at top with blank line`: `"# T\n\nbody\n"` → `"theme: Folio, 3\n\n# T\n\nbody\n"`, and `parse(result).slides.count == 1`.
  - `inserts above other metadata`: `"footer: x\n\n# T\n"` → `"theme: Folio, 3\nfooter: x\n\n# T\n"`.
  - `keeps CRLF`: `"theme: Dark\r\n\r\n# T\r\n"` → `"theme: Folio, 3\r\n\r\n# T\r\n"`.
  - `keeps missing final newline`: `"theme: Dark\n\n# T"` → `"theme: Folio, 3\n\n# T"`.
  - `leaves code and slides alone`: `"# T\n\n```\ntheme: Dark\n```\n"` → only a top insertion; the fenced line is unchanged.
  - `commented directive`: `"theme: Dark <!-- old -->\n\n# T"` throws `COMMENTED_DIRECTIVE`.
  - `always writes variant 1`: variant 1 → `theme: Folio, 1`.
  - `refuses on revision mismatch`: write a temp file, call `write(… expectedRevision: "deadbeef")` → throws `REVISION_MISMATCH`, file bytes unchanged.
  - `write returns new revision`: revision returned equals `revision(of:)` of the new file bytes.
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement per the rules above. Split lines with `source.components(separatedBy: "\n")` to keep `\r` on each line.
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat: rewrite the theme directive of a deck`.

### Task 4: Sample slides, theme choices and the preview renderer

**Files:**
- Create: `Sources/DeckPerfect/ThemePicker/ThemeSampleSlides.swift`, `Sources/DeckPerfect/ThemePicker/ThemePreviewRenderer.swift`
- Test: `Sources/DeckPerfectTests/ThemePickerTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum ThemeSampleSlides {
      /// 0-based indices: first slide; first later with paragraph/list/quote/table; first later with
      /// code/math/mermaid/plot/qr/inline image or background/split images. Distinct, ascending, ≤ 3.
      public static func pick(_ deck: SlideDeck) -> [Int]
  }
  public struct ThemeChoice {
      public var id: String            // theme identifier
      public var directiveName: String // what goes after `theme:`
      public var document: ThemeDocument
      public init(id: String, directiveName: String, document: ThemeDocument)
      public static func bundled() -> [ThemeChoice]   // BuiltInThemes.names, directiveName = document.name
      public func label(variant: Int) -> String       // "\(directiveName) \(variant)", variant 1-based
  }
  public final class ThemePreviewRenderer {
      public init(deck: SlideDeck, images: ImageLoader)
      /// Last build step; height = width × aspect of the deck. Cached per (theme id, variant, slide, width).
      public func image(_ theme: ThemeChoice, variantIndex: Int, slideIndex: Int, pixelWidth: Int) -> CGImage?
      /// Overflowing slides and fonts that fell back, gathered while rendering this combination.
      public func warnings(_ theme: ThemeChoice, variantIndex: Int) -> [String]
      public var aspect: CGFloat { get } // height / width
  }
  ```
  One `SlideRasterizer` per (theme id, variant), built from `StylesheetResolver(theme:variantIndex:)` — never from the deck's own directive. Font warnings: diff `FontResolver.shared.resolutions` before/after the first render of a combination (fallback or generic only).

- [ ] **Step 1:** Tests: `samples default` (deck: title-only slide, slide with list, slide with code, another code slide → `[0,1,2]`); `samples headers only` (three header-only slides → `[0]`); `one-slide deck` → `[0]`; `bundled choices` (`ThemeChoice.bundled().map(\.directiveName) == ["Plain","Dark","Ink","Zodiak","Folio","Signal","Rally"]` — adjust to the actual `name` fields; label `"Folio 3"`); `preview ignores the deck theme` (deck with `theme: Dark` rendered with Plain variant 1 at width 160: the top-left pixel equals Plain's background, not Dark's; size 160×90).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat: render a deck's sample slides in any theme`.

### Task 5: ThemeContactSheet

**Files:**
- Create: `Sources/DeckPerfect/ThemePicker/ThemeContactSheet.swift`
- Test: `Sources/DeckPerfectTests/ThemePickerTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct ContactCell { public var image: CGImage?; public var label: String; public var highlighted: Bool
                              public init(image: CGImage?, label: String, highlighted: Bool = false) }
  public enum ThemeContactSheet {
      public static let maxSide = 4096
      /// Grid of rows (each row may be shorter), labels under each cell, highlighted cells outlined.
      public static func image(rows: [[ContactCell]], cellSize: CGSize) -> CGImage?
      public static func rowHeight(cellSize: CGSize) -> CGFloat   // cell + label + gap
      public static func rowsPerPage(cellSize: CGSize) -> Int     // how many rows fit in maxSide
      public static func png(_ image: CGImage) -> Data?
  }
  ```
  Neutral light background; labels drawn with CoreText, system font. A `nil` image draws an empty grey cell (render failed).

- [ ] **Step 1:** Tests: `sheet size` (2 rows of 3 cells at 160×90 → width and height equal margin/gap arithmetic of the implementation, both > 0, width ≥ 3×160); `ragged rows` (rows of 4 and 3 → width from the longest); `rows per page` (`rowsPerPage(320×180) * rowHeight ≤ 4096`); `png round-trip` (`CGImageSourceCreateWithData` reads the PNG back with the same size).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat: compose theme previews into a labelled sheet`.

### Task 6: MCP tools `preview_themes` and `set_document_theme`

**Files:**
- Create: `Sources/DeckPerfect/MCP/MCPThemePickerTools.swift` (an `extension` adding `func themePickerTools() -> [MCPTool]`, registered where the other tool groups are)
- Modify: `Sources/DeckPerfect/MCP/ThemeLibrary.swift` (add `func directiveName(for entry: Entry) -> String`), `Sources/DeckPerfect/MCP/MCPDocuments.swift` if needed to reload after a write, `docs/superpowers/specs/2026-12-18-mcp-server-design.md` (non-goal line → "except `set_document_theme`, see 2026-12-21-visual-theme-selector-design.md")
- Test: `Sources/DeckPerfectTests/MCPServerTests.swift`

**Interfaces:**
- Consumes: Tasks 3–5.
- `directiveName(for:)`: `entry.name` when it contains no `,` and `resolve(directive: entry.name)?.id == entry.id`, else `entry.id`.
- `preview_themes` input: `documentID` (req), `themeIDs` [string], `slideNumbers` [int ≥1, ≤3 items], `cellPixelWidth` (64…640, default 320), `offset` (int ≥0), `outputPath` (string), `overwrite` (bool). Overview when `themeIDs` is absent or has ≥2 entries: rows = themes, cells = variants on the first sample slide. Close-up when exactly one: rows = variants, cells = sample slides. Rows past `rowsPerPage` → `nextOffset`. Output: image block always; structured `documentRevision`, `sampleSlides` (1-based), `currentTheme` (`themeJSON` of the document's context), `cells` [{`label`,`themeID`,`variantID`,`row`,`column`,`warnings`}], `nextOffset`, `outputPath`. The current theme's cells are highlighted. Description ends: "Show the image to the user and let them choose; then call set_document_theme with the documentRevision returned here."
- `set_document_theme` input: `documentID`, `themeID`, `variantID` (req), `expectedDocumentRevision`. Writes via `ThemeDirectiveWriter.write(to: document.url, name: directiveName, variant:, expectedRevision:)`, then `document.refresh()`, `document.appliedTheme = nil`. Output: `documentRevision`, `line`, `location`, `warnings` (library theme → "the CLI without --mcp does not read the theme library: it will render Plain"). Hints: `readOnly: false, destructive: false, idempotent: true`. Writer failures → `ToolError(code, description)`.

- [ ] **Step 1:** Tests: `preview_themes overview` (3-slide deck → one image content block with `mimeType` `image/png`, `cells.count` = sum of variants of all bundled themes, the cell labelled `"Plain 1"` exists); `preview_themes close-up` (`themeIDs: ["folio"]` → rows = Folio variants, cells per row = sample count); `preview_themes bad slide` (`slideNumbers: [99]` → `SLIDE_NOT_FOUND`); `set_document_theme writes` (file then starts with `theme: Folio, 3`, `get_document_state` theme `folio`/`3`, source `directive`); `set_document_theme revision mismatch` (`expectedDocumentRevision: "x"` → `REVISION_MISMATCH`, file unchanged); `library name fallback` (create a theme named `"Talk, dark"` via `create_theme`, set it → file line uses its themeID, `warnings` non-empty).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement and update the MCP spec's non-goal line.
- [ ] **Step 4:** Run — PASS.
- [ ] **Step 5:** Commit `feat(mcp): preview_themes and set_document_theme`.

### Task 7: CLI `--choose-theme` window

**Files:**
- Create: `Sources/DeckPerfect/ThemePicker/ThemePickerOptions.swift`, `Sources/DeckPerfect/ThemePicker/ThemePickerApp.swift`
- Modify: `Sources/DeckPerfectCLI/main.swift` (dispatch like `--mcp`, usage text)
- Test: `Sources/DeckPerfectTests/ThemePickerTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct ThemePickerOptions: Equatable {
      public var input: URL
      public var slideNumbers: [Int]?          // --preview-slides 2,5,7 (1-based)
      public var aspectRatio: AspectRatio?     // -a
      public var engines: URL?                 // --engines
      public var fontSubstitutions: [String: String] = [:]
      public var usesOpenFontCatalog = true
      public static func parse(_ arguments: [String]) throws -> ThemePickerOptions // arguments include --choose-theme
  }
  public enum ThemePickerApp {
      public enum Outcome: Equatable { case chosen(name: String, variant: Int), cancelled }
      /// Opens the window; returns when it closes. Throws on an empty deck.
      public static func run(deck: SlideDeck, images: ImageLoader, samples: [Int]) throws -> Outcome
  }
  ```
  Parse errors (unknown option, `--preview-slides` not a list of integers ≥1, more than 3, missing input) throw with a message; the CLI prints `error: …` and exits 2.
- Window (spec sketch): left scroll view, one row per bundled theme, one thumbnail per variant (first sample, ~200 px wide); right panel, the selection on all samples and its warnings; bottom `Cancel` / `Use <label>`. Click selects; double-click or Return chooses; arrows move; Esc cancels; current deck theme preselected and outlined. Thumbnails fill in progressively (schedule renders one at a time on the main run loop). Same activation set-up as `PresenterApp.run`; `NSApp.stop` on close.
- CLI flow: read `TextBundle.markdownFile(for:)`, keep its revision, parse, apply `-a`, set fonts/engines as `DeckPerfect.prepare` does, validate `slideNumbers` against the deck (exit 2), run the window; on `.chosen` call `ThemeDirectiveWriter.write(… expectedRevision: revision)`, print `theme: Folio, 3 → talk.md`, exit 0; on failure `error: …` on stderr, exit 1; on `.cancelled` exit 0.

- [ ] **Step 1:** Tests: `picker options` (`["talk.md","--choose-theme","--preview-slides","2,5","-a","4:3"]` → slideNumbers `[2,5]`, aspect `.fourByThree` (actual case name)); `picker options reject` (`--notes` → throws; `--preview-slides 0` → throws; `--preview-slides 1,2,3,4` → throws; no input → throws).
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement options, window, CLI wiring and usage line `--choose-theme  Choose a theme by eye in a window; writes theme: Name, n into the deck`.
- [ ] **Step 4:** Run tests — PASS; `swift build` clean.
- [ ] **Step 5:** Manual check: `swift run deckperfect Examples/showcase.md --choose-theme` on a copy of the file; pick a theme; confirm the line and that Esc leaves the file untouched.
- [ ] **Step 6:** Commit `feat(cli): --choose-theme window`.

### Task 8: Documentation

**Files:**
- Modify: `README.md` (options table + a "Choosing a theme" section), `AUTHORING.md` (theme section: mention `--choose-theme` and the MCP tools)

- [ ] **Step 1:** Write the sections; MCP tools list in README gains the two tools.
- [ ] **Step 2:** `swift build && swift run deckperfect-tests` — PASS (the embedded docs regenerate).
- [ ] **Step 3:** Commit `docs: the visual theme selector`.
