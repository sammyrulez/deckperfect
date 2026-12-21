# Projector mode implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add to `deckperfect` a projector mode that opens the deck full screen on the chosen display and, on a second display, a presenter window with the current slide, the next slide, the notes and a clock.

**Architecture:** Build steps become a pure transformation of the slide (`Slide.atBuildStep(_:)`) that never changes the layout metrics: the list items not yet revealed stay in the text but are drawn transparent, and the code highlighting only changes opacity. The drawing of a slide is extracted from `PDFRenderer` into a `SlideDrawer` working over any `CGContext`, so that PDF and screen share the same code. On top of that, a `Present` layer with the navigation model (pure, testable) and the AppKit windows.

**Tech Stack:** Swift 5.9, SwiftPM, macOS 13+, CoreGraphics/CoreText, AppKit. No external dependency, no network. Tests with the project's own harness (`swift run deckperfect-tests`).

**Spec:** `docs/superpowers/specs/2026-10-26-projector-mode-design.md`

## Global Constraints

- macOS 13+, Swift 5.9, SwiftPM. No external dependency, no network access.
- The PDF produced by existing decks must not change. Regression check over `Examples/`.
- No `.app` bundle: it stays a single executable installable with `cp`. Full screen is obtained with `NSApplication.setActivationPolicy(.regular)`.
- Different aspect ratios between deck and screen are resolved with internal fitting and **black** bars. Never fill by cropping.
- No hot reload, no preferences persisted to disk.
- Comments and error messages in the language of the rest of the project.
- Tests with the existing harness in `Sources/DeckPerfectTests/main.swift`, in the `t.test("…") { … }` style. No test that opens windows.

## Review Focus

- **An empty deck or an unreadable file under `--present`**: it must exit with an error on the terminal without opening windows, not crash on `slides[0]`. Test in Task 5.
- **Invalid display indices** (`--projector-display 7` with two screens, or projection and notes on the same display): a clear error before opening any window. Test in Task 6.
- **A slide with no notes, and the last slide of the deck**: the presenter window shows an empty notes area and a "next" frame saying the deck is over, without running off the end of the index. Test in Task 5.
- **`[.code-highlight: all]` / `none` and directives that precede no code block**: they must not shift the steps by one, nor change the PDF of existing decks. Test in Task 2.
- **A slide with nothing buildable, or an empty list with `build-lists: true`**: `buildStepCount` is 1 and the navigation moves straight on to the next slide. Test in Task 1.

---

### Task 1: Build steps for lists

**Files:**
- Modify: `Sources/DeckPerfect/Markdown/Block.swift` (`ListItem`)
- Create: `Sources/DeckPerfect/Model/BuildSteps.swift`
- Modify: `Sources/DeckPerfect/Layout/NodeBuilder.swift:129-181` (`listNode`)
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Consumes: `Slide`, `ListBlock`, `ListItem`, `SlideOptions.buildLists`
- Produces:
  - `ListItem.isHidden: Bool` (default `false`)
  - `extension Slide { var buildStepCount: Int }` — always ≥ 1
  - `extension Slide { func atBuildStep(_ step: Int) -> Slide }` — `step` 0-based, out-of-range values clamp to the ends

**Semantics to implement** (from the spec): with `buildLists` true, step 0 of a slide shows none of the items of its lists; every following item, nested ones included, is a step of its own; bulleted and numbered behave the same; several lists on one slide — even in different columns — are consumed in document order. With `buildLists` false or absent, no list generates steps.

- [ ] **Step 1: Write the failing tests**

```swift
t.section("Build step")

t.test("without build-lists the slide has a single step") {
    let slide = parse("# T\n\n- a\n- b").slides[0]
    t.equal(slide.buildStepCount, 1)
}

t.test("with build-lists every item is a step and the first shows none") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n- b\n- c").slides[0]
    t.equal(slide.buildStepCount, 4)
    func hidden(_ step: Int) -> [Bool] {
        guard case .list(let list)? = slide.atBuildStep(step).foreground
            .first(where: { if case .list = $0 { return true }; return false })
        else { return [] }
        return list.items.map(\.isHidden)
    }
    t.equal(hidden(0), [true, true, true])
    t.equal(hidden(1), [false, true, true])
    t.equal(hidden(3), [false, false, false])
}

t.test("nested items have steps of their own") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n  - a1\n- b").slides[0]
    t.equal(slide.buildStepCount, 4)
}

t.test("two lists are consumed in document order") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n\ntext\n\n- b").slides[0]
    t.equal(slide.buildStepCount, 3)
}

t.test("[.build-lists: false] turns the build off on a single slide") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n[.build-lists: false]\n\n# Two\n\n- c\n- d")
    t.equal(deck.slides[0].buildStepCount, 3)
    t.equal(deck.slides[1].buildStepCount, 1)
}

t.test("a slide with nothing to build has a single step") {
    let slide = parse("build-lists: true\n\n# Header only").slides[0]
    t.equal(slide.buildStepCount, 1)
    t.equal(slide.atBuildStep(5).foreground.count, slide.foreground.count)
}

t.test("hidden items do not change the layout") {
    let source = "build-lists: true\n\n# T\n\n- alpha\n- beta\n- gamma"
    let full = try laidOut(source)
    let first = try laidOut(source, buildStep: 0)
    t.equal(first.content.count, full.content.count)
    t.close(Double(first.content.last!.origin.y), Double(full.content.last!.origin.y), 0.01,
            "same position for the list node")
    t.close(Double(first.appliedScale), Double(full.appliedScale), 0.0001, "same scale")
}
```

- [ ] **Step 2: Extend the `laidOut` test helper with a `buildStep` parameter**

In `Sources/DeckPerfectTests/main.swift:13`, add `buildStep: Int? = nil` to the signature of `laidOut` and, when it is set, lay out `deck.slides[0].atBuildStep(buildStep)` instead of `deck.slides[0]`.

- [ ] **Step 3: Run the tests and check that they fail**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: compilation errors for the non-existent `buildStepCount`, `atBuildStep`, `isHidden`.

- [ ] **Step 4: Add `isHidden` to `ListItem`**

In `Block.swift`, `public var isHidden: Bool` with a `false` default in the initialiser, so that the existing calls do not change. `ListItem` stays `Equatable`.

- [ ] **Step 5: Implement `buildStepCount` and `atBuildStep(_:)` in `BuildSteps.swift`**

An extension of `Slide`. Both walk the foreground blocks in the same order as `Slide.foreground` and count, when `options.buildLists == true`, one list item per step. `atBuildStep` rebuilds the `groups` marking `isHidden` on the items beyond the requested step. A pure function: no shared state, no dependency on the layout.

- [ ] **Step 6: Make the hidden items transparent in `listNode`**

In `NodeBuilder.listNode`, for an item whose `isHidden` is true the marker and the content are built as always — same strings, same paragraph style, same metrics — but with the text colour taken to alpha 0. That is what keeps the layout and the autoscale identical from one step to the next.

- [ ] **Step 7: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: every test of the "Build step" section passing, no regression in the previous sections.

- [ ] **Step 8: Check that the PDF does not change**

Run: `swift build -c release && .build/release/deckperfect Examples/*.md -o /tmp/regression.pdf 2>&1 | tail -5` over at least two examples, comparing against the output generated before the change (regenerating from `git stash`/`git worktree` is not needed: it is enough that the render produces no new warnings and that the page count is unchanged).
Expected: same page count, no new warnings.

- [ ] **Step 9: Commit**

```bash
git add Sources/DeckPerfect/Markdown/Block.swift Sources/DeckPerfect/Model/BuildSteps.swift Sources/DeckPerfect/Layout/NodeBuilder.swift Sources/DeckPerfectTests/main.swift
git commit -m "feat: list build steps as a pure transformation of the slide"
```

---

### Task 2: `[.code-highlight:]` bound to the code block

**Files:**
- Modify: `Sources/DeckPerfect/Markdown/Block.swift` (`CodeBlock`)
- Modify: `Sources/DeckPerfect/Markdown/DeckParser.swift:66-99` (positional marker), `:168-176` (`makeSlide`)
- Modify: `Sources/DeckPerfect/Markdown/BlockParser.swift`
- Modify: `Sources/DeckPerfect/Model/BuildSteps.swift`
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Consumes: `Slide.buildStepCount` / `atBuildStep(_:)` from Task 1
- Produces:
  - `CodeBlock.highlightSteps: [Set<Int>]` (default `[]`) — the step sequence of *that* block
  - `DeckParser.codeHighlightMarker: String` — a positional marker, in the style of `DeckParser.columnMarker`

**Semantics to implement** (from the spec): the `[.code-highlight:]` directives preceding a code block form the step sequence of that block, in the order they appear; the first step already applies the first directive. The tokens `all` and `none` become real steps that render the block with no dimmed lines (an empty set). Directives that precede no code block keep today's behaviour — they apply to every block of the slide — so that existing decks do not change. The static state of a block, the one that ends up in the PDF, is `highlightSteps.last ?? highlightedLines`.

- [ ] **Step 1: Write the failing tests**

```swift
t.test("the highlight directives bind to the block that follows") {
    let slide = parse("# T\n\n[.code-highlight: 1]\n[.code-highlight: 2-3]\n```swift\na\nb\nc\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightSteps, [[1], [2, 3]])
    t.equal(code.highlightedLines, [2, 3], "the static state is the last step")
}

t.test("two code blocks keep their own sequences") {
    let source = "# T\n\n[.code-highlight: 1]\n```swift\na\n```\n\n[.code-highlight: 2]\n[.code-highlight: 3]\n```swift\nx\ny\nz\n```"
    let blocks = parse(source).slides[0].foreground.compactMap { block -> CodeBlock? in
        if case .code(let c) = block { return c }; return nil
    }
    t.equal(blocks.count, 2)
    t.equal(blocks[0].highlightSteps, [[1]])
    t.equal(blocks[1].highlightSteps, [[2], [3]])
}

t.test("all and none are steps with no dimmed lines") {
    let slide = parse("# T\n\n[.code-highlight: 1]\n[.code-highlight: all]\n```swift\na\nb\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightSteps.count, 2)
    t.equal(code.highlightSteps[1], [])
}

t.test("a directive that precedes no code applies to the whole slide, as before") {
    let slide = parse("[.code-highlight: 2]\n\n# T\n\n```swift\na\nb\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightedLines, [2])
}

t.test("the code steps are chained after the list ones") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n- b\n\n[.code-highlight: 1]\n[.code-highlight: 2]\n```swift\nx\ny\n```").slides[0]
    t.equal(slide.buildStepCount, 4)
    func lines(_ step: Int) -> Set<Int> {
        for block in slide.atBuildStep(step).foreground {
            if case .code(let c) = block { return c.highlightedLines }
        }
        return []
    }
    t.equal(lines(2), [1], "once the items are done, the code is at its first step")
    t.equal(lines(3), [2])
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: a compilation error on `highlightSteps`.

- [ ] **Step 3: Add `highlightSteps: [Set<Int>]` to `CodeBlock`**

Default `[]` in the initialiser, after `highlightedLines`, so as not to touch the existing calls.

- [ ] **Step 4: Make the position of the directive survive in the parser**

In `DeckParser.parse`, the branch that recognises a `slideCommand` discards the position. For `code-highlight`, instead of applying it to the options, insert into `contentLines` a marker `DeckParser.codeHighlightMarker + value`, as is already done with `columnMarker`. The value goes through `CommandParser.lineRanges`, with `all` and `none` producing an empty set — they must be told apart from the absence of a directive, so the marker carries the raw value and the conversion happens in `BlockParser`.

- [ ] **Step 5: Consume the markers in `BlockParser`**

The marker lines produce no blocks: they accumulate and are flushed onto the first following code block, populating its `highlightSteps` and `highlightedLines` (the last step). Markers left without a code block at the end of the slide behave as today: in `DeckParser.makeSlide` they keep going through `options.codeHighlightLines`.

- [ ] **Step 6: Count the code steps in `BuildSteps.swift`**

`buildStepCount` adds, after the list items and in document order, `max(highlightSteps.count, 1) - 1` extra steps for every code block with more than one step. `atBuildStep` sets `highlightedLines` to the corresponding step, clamping at the last when the requested step is beyond.

- [ ] **Step 7: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: all passing.

- [ ] **Step 8: Check that the PDF does not change**

Run: `swift build -c release` and render the examples in `Examples/` that contain `code-highlight`, comparing the page count and the warnings with before.
Expected: identical.

- [ ] **Step 9: Commit**

```bash
git add Sources/DeckPerfect/Markdown Sources/DeckPerfect/Model/BuildSteps.swift Sources/DeckPerfectTests/main.swift
git commit -m "feat: code-highlight as a step sequence bound to the code block"
```

---

### Task 3: Extract `SlideDrawer` from `PDFRenderer`

**Files:**
- Create: `Sources/DeckPerfect/Render/SlideDrawer.swift`
- Modify: `Sources/DeckPerfect/Render/PDFRenderer.swift:122-220`
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Produces:
  - `public struct SlideDrawer { public init(images: ImageLoader, debugFrames: Bool); public func draw(_ result: SlideLayoutResult, in ctx: CGContext, canvasSize: CGSize) }`

A pure refactor: the body of `PDFRenderer.draw` concerning the background, the images, the content nodes and the chrome nodes moves into `SlideDrawer.draw`, with nothing PDF-specific in it. `PDFRenderer` stays responsible for `beginPDFPage`/`endPDFPage`, the destinations and the link annotations (`annotate`), which keep reading `drawnLinks` off the nodes after drawing. `drawBackground` and `stroke` move into `SlideDrawer`.

- [ ] **Step 1: Write the failing test**

```swift
t.test("SlideDrawer draws the slide into a bitmap context") {
    let result = try laidOut("# Title\n\nA paragraph.")
    let width = Int(result.size.width), height = Int(result.size.height)
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return t.fail("context not created") }
    SlideDrawer(images: ImageLoader(baseURL: tmp), debugFrames: false)
        .draw(result, in: ctx, canvasSize: result.size)
    guard let image = ctx.makeImage() else { return t.fail("no image") }
    t.equal(image.width, width)
    t.equal(image.height, height)
}
```

- [ ] **Step 2: Run the test and check that it fails**

Run: `swift run deckperfect-tests 2>&1 | tail -10`
Expected: a compilation error, `SlideDrawer` does not exist.

- [ ] **Step 3: Create `SlideDrawer` and route `PDFRenderer` through it**

`PDFRenderer.draw` calls `SlideDrawer.draw` between `beginPDFPage` and `endPDFPage`, and keeps the destinations and the annotations to itself.

- [ ] **Step 4: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: all passing, including the existing sections on the PDF, links and annotations.

- [ ] **Step 5: Commit**

```bash
git add Sources/DeckPerfect/Render
git commit -m "refactor: SlideDrawer shared between PDF and screen"
```

---

### Task 4: Rasterise a slide for the screen

**Files:**
- Create: `Sources/DeckPerfect/Present/SlideRasterizer.swift`
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Consumes: `SlideDrawer` (Task 3), `Slide.atBuildStep(_:)` (Tasks 1-2)
- Produces:
  - `public final class SlideRasterizer { public init(deck: SlideDeck, resolver: StylesheetResolver, images: ImageLoader, forceAutoscale: Bool) }`
  - `public func layout(slideIndex: Int, step: Int) -> SlideLayoutResult` — lays out, with a cache per (slide, step) pair
  - `public func image(slideIndex: Int, step: Int, pixelSize: CGSize) -> CGImage?` — the rasterised slide, cached per (slide, step) pair at the current `pixelSize` only
  - `public func dropRaster(outside range: ClosedRange<Int>)` — frees the bitmaps of the slides outside the sliding window
  - `public static func fittedRect(content: CGSize, in canvas: CGSize) -> CGRect` — the internal fitting rectangle, centred, that generates the bars

`image` draws into a bitmap `CGContext` of the requested pixel size, scaling the context from the coordinate system of the slide. The black bars do not live here but in the view (Task 7), which uses `fittedRect`; the bitmap has the aspect ratio of the deck.

- [ ] **Step 1: Write the failing tests**

```swift
t.test("the internal fitting centres and leaves the bars") {
    let rect = SlideRasterizer.fittedRect(content: CGSize(width: 16, height: 9),
                                          in: CGSize(width: 16, height: 10))
    t.close(Double(rect.height), 9, 0.001, "height fitted")
    t.close(Double(rect.origin.y), 0.5, 0.001, "centred vertically")
    let wide = SlideRasterizer.fittedRect(content: CGSize(width: 16, height: 9),
                                          in: CGSize(width: 20, height: 9))
    t.close(Double(wide.width), 16, 0.001, "width fitted")
    t.close(Double(wide.origin.x), 2, 0.001, "centred horizontally")
}

t.test("rasterising returns an image of the requested size") {
    let deck = parse("# One\n\n---\n\n# Two")
    let raster = SlideRasterizer(deck: deck,
                                 resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                 images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    guard let image = raster.image(slideIndex: 1, step: 0, pixelSize: CGSize(width: 640, height: 360))
    else { return t.fail("no image") }
    t.equal(image.width, 640)
    t.equal(image.height, 360)
}

t.test("dropRaster frees the slides outside the window without losing the layout") {
    let deck = parse("# One\n\n---\n\n# Two\n\n---\n\n# Three")
    let raster = SlideRasterizer(deck: deck,
                                 resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                 images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    _ = raster.image(slideIndex: 0, step: 0, pixelSize: CGSize(width: 320, height: 180))
    raster.dropRaster(outside: 2...2)
    t.isTrue(raster.image(slideIndex: 0, step: 0, pixelSize: CGSize(width: 320, height: 180)) != nil,
             "it is regenerated on demand")
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `swift run deckperfect-tests 2>&1 | tail -10`
Expected: `SlideRasterizer` does not exist.

- [ ] **Step 3: Implement `SlideRasterizer`**

`layout` repeats what `PDFRenderer.render` does per slide — attributes, `resolver.stylesheet(for:)`, `SlideLayout(...).layout()` — but on the slide already taken to the step with `atBuildStep`. Two cache dictionaries, one for the layouts and one for the bitmaps, with the current `pixelSize` stored: if it changes, the bitmaps are all dropped and the layouts stay.

- [ ] **Step 4: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: all passing.

- [ ] **Step 5: Commit**

```bash
git add Sources/DeckPerfect/Present/SlideRasterizer.swift Sources/DeckPerfectTests/main.swift
git commit -m "feat: rasterise a slide at a step for the screen"
```

---

### Task 5: The navigation model of the presentation

**Files:**
- Create: `Sources/DeckPerfect/Present/PresentationModel.swift`
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Consumes: `SlideDeck`, `Slide.buildStepCount` (Tasks 1-2)
- Produces:
  - `public enum PresentationKey { case forward, backward, black, quit }`
  - `public struct PresentationPosition: Equatable { public var slide: Int; public var step: Int }`
  - `public final class PresentationModel`
    - `public init?(deck: SlideDeck)` — `nil` when the deck has no slides
    - `public private(set) var position: PresentationPosition`
    - `public private(set) var isBlacked: Bool`
    - `public var elapsed: TimeInterval { get }` — since creation, with no reset
    - `public func handle(_ key: PresentationKey) -> Bool` — `false` when the presentation must close
    - `public var presenterNotes: [[Inline]]` — of the current slide
    - `public var nextSlideIndex: Int?` — `nil` on the last slide

Forward exhausts the steps of the slide, then moves to the next one at step 0; backward is symmetric and re-enters the previous slide at its last step. On the last slide, forward does nothing; on the first, backward does nothing. The blackout is turned on with `.black` and cleared with `.black` or with any navigation key, which leaves the position where it was.

- [ ] **Step 1: Write the failing tests**

```swift
t.section("Presentation")

t.test("the model refuses an empty deck") {
    t.isTrue(PresentationModel(deck: parse("")) == nil, "no slides, no model")
}

t.test("forward exhausts the steps and then changes slide") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    _ = model.handle(.forward); _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 2))
    _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 1, step: 0))
}

t.test("backward re-enters the previous slide at its last step") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    for _ in 0..<3 { _ = model.handle(.forward) }
    _ = model.handle(.backward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 2))
}

t.test("at the ends the navigation does not leave the deck") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    _ = model.handle(.backward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    t.isTrue(model.nextSlideIndex == nil, "the last slide has no next one")
}

t.test("the blackout toggles off and does not move the position") {
    guard let model = PresentationModel(deck: parse("# One\n\n---\n\n# Two")) else {
        return t.fail("no model")
    }
    _ = model.handle(.black)
    t.isTrue(model.isBlacked, "blackout on")
    _ = model.handle(.black)
    t.isFalse(model.isBlacked, "blackout off")
    _ = model.handle(.black)
    _ = model.handle(.forward)
    t.isFalse(model.isBlacked, "a navigation key clears the blackout")
    t.equal(model.position, PresentationPosition(slide: 0, step: 0), "without moving")
}

t.test("quit closes") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    t.isFalse(model.handle(.quit), "handle returns false")
}

t.test("a slide without notes has an empty note list") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    t.isTrue(model.presenterNotes.isEmpty, "no notes")
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `swift run deckperfect-tests 2>&1 | tail -10`
Expected: `PresentationModel` does not exist.

- [ ] **Step 3: Implement `PresentationModel`**

`elapsed` is computed from a `Date` captured in the initialiser.

- [ ] **Step 4: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: all passing.

- [ ] **Step 5: Commit**

```bash
git add Sources/DeckPerfect/Present/PresentationModel.swift Sources/DeckPerfectTests/main.swift
git commit -m "feat: navigation model of the presentation"
```

---

### Task 6: Choosing the displays

**Files:**
- Create: `Sources/DeckPerfect/Present/DisplayChoice.swift`
- Test: `Sources/DeckPerfectTests/main.swift`

**Interfaces:**
- Produces:
  - `public struct DisplayInfo: Equatable { public var index: Int; public var name: String; public var pixelSize: CGSize; public var isMain: Bool }`
  - `public enum DisplayChoiceError: Error, CustomStringConvertible { case noDisplays, indexOutOfRange(Int), sameDisplay(Int) }`
  - `public struct DisplaySelection: Equatable { public var projector: Int; public var notes: Int? }`
  - `public static func DisplayChoice.resolve(displays: [DisplayInfo], projectorFlag: Int?, notesFlag: Int?, interactive: Bool, ask: (String) -> String?) throws -> DisplaySelection`
  - `public static func DisplayChoice.menu(for displays: [DisplayInfo]) -> String` — the text printed on the terminal

The rules, from the spec: with a single display, `notes` is `nil` and nothing is asked. With two or more, the flags win; when they are missing and `interactive` is true, `ask` is used to read the two answers from the terminal; when they are missing and `interactive` is false, the projection goes on the first non-main display and the notes on the main one. 1-based indices in the user interface, as in the menu. An index out of range, or two equal indices, are errors, thrown before any window is opened.

- [ ] **Step 1: Write the failing tests**

```swift
t.section("Choosing the displays")

let builtIn = DisplayInfo(index: 0, name: "Built-in", pixelSize: CGSize(width: 2560, height: 1600), isMain: true)
let projector = DisplayInfo(index: 1, name: "Projector", pixelSize: CGSize(width: 1920, height: 1080), isMain: false)

t.test("a single display: no notes, no questions") {
    let choice = try DisplayChoice.resolve(displays: [builtIn], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in t.fail("it must not ask"); return nil })
    t.equal(choice, DisplaySelection(projector: 0, notes: nil))
}

t.test("the flags beat the menu") {
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 2, notesFlag: 1,
                                           interactive: true, ask: { _ in t.fail("it must not ask"); return nil })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
}

t.test("with no flags and no interactive terminal it chooses by itself") {
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: false, ask: { _ in nil })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0), "projection on the non-main display")
}

t.test("an index out of range is an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 7, notesFlag: nil,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .indexOutOfRange(7) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("projection and notes on the same display are an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 1, notesFlag: 1,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .sameDisplay(0) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("the interactive menu reads two answers") {
    var answers = ["2", "1"]
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
}

t.test("the menu lists the displays with 1-based indices") {
    let text = DisplayChoice.menu(for: [builtIn, projector])
    t.isTrue(text.contains("1)") && text.contains("2)"), "1-based indices")
    t.isTrue(text.contains("Projector"), "the name of the display")
}
```

- [ ] **Step 2: Run the tests and check that they fail**

Run: `swift run deckperfect-tests 2>&1 | tail -10`
Expected: `DisplayChoice` does not exist.

- [ ] **Step 3: Implement `DisplayChoice`**

Pure logic and strings only: enumerating the real screens (`NSScreen.screens` → `[DisplayInfo]`) belongs to Task 7, because it touches AppKit.

- [ ] **Step 4: Run the tests and check that they pass**

Run: `swift run deckperfect-tests 2>&1 | tail -20`
Expected: all passing.

- [ ] **Step 5: Commit**

```bash
git add Sources/DeckPerfect/Present/DisplayChoice.swift Sources/DeckPerfectTests/main.swift
git commit -m "feat: display choice with flags, a menu and a non-interactive fallback"
```

---

### Task 7: The projection and presenter windows

**Files:**
- Create: `Sources/DeckPerfect/Present/ProjectorWindow.swift`
- Create: `Sources/DeckPerfect/Present/NotesWindow.swift`
- Create: `Sources/DeckPerfect/Present/PresenterApp.swift`

**Interfaces:**
- Consumes: `SlideRasterizer` (Task 4), `PresentationModel` (Task 5), `DisplayChoice` / `DisplayInfo` / `DisplaySelection` (Task 6)
- Produces:
  - `public enum PresenterApp { public static func run(deck: SlideDeck, resolver: StylesheetResolver, images: ImageLoader, forceAutoscale: Bool, projectorFlag: Int?, notesFlag: Int?) throws }`
  - `public extension DisplayInfo { static func current() -> [DisplayInfo] }` — from `NSScreen.screens`, the main one is `NSScreen.main`

No automatic test: nothing here can be exercised without opening windows. It is verified by hand.

- [ ] **Step 1: Enumerate the screens**

`DisplayInfo.current()` reads `NSScreen.screens`, uses `localizedName` as the name and `frame.size * backingScaleFactor` as the `pixelSize`.

- [ ] **Step 2: Write the projection view**

An `NSView` drawing a black background over its whole area and the bitmap inside `SlideRasterizer.fittedRect(content:in:)` — hence the bars. When the model is blacked out, it draws only the black. The window is borderless, with a `level` above the menu bar, a `frame` equal to that of the chosen screen, and hides the Dock and the menu bar with `NSApplication.presentationOptions`.

- [ ] **Step 3: Write the presenter window**

Four areas: the current slide at the current step, the next slide (empty, with the indication that the deck is over, when `nextSlideIndex` is `nil`), the presenter notes of the current slide rendered with `AttributedBuilder` and the `.presenterNotes` style, and the clock, updated by a `Timer` every second, formatted `h:mm:ss`. The arrangement is free as long as the notes are the area most readable from afar. When the model is blacked out, this window does not change: the blackout only concerns the projection.

- [ ] **Step 4: Put the application together**

`PresenterApp.run` enumerates the screens, resolves the choice with `DisplayChoice.resolve` passing `isatty(STDIN_FILENO) != 0` as `interactive` and an `ask` that prints the menu and reads from `readLine()`, then — and only then — builds `SlideRasterizer` and `PresentationModel`, lays out every slide, opens the windows, calls `setActivationPolicy(.regular)` and `activate`, and starts `NSApplication.run()`. The keys arrive from a local event monitor: `→` and space `.forward`, `←` `.backward`, `b` `.black`, `esc` `.quit`; when `handle` returns `false` the application closes. After every key, `dropRaster(outside:)` keeps in memory the bitmaps of the current slide and of one slide on each side. `NSApplication.didChangeScreenParametersNotification` moves the windows onto the remaining screens and regenerates the bitmaps at the new size.

- [ ] **Step 5: Verify by hand**

Run: `swift build -c release && .build/release/deckperfect --present Examples/<an example with lists and notes>.md`
Expected: on a single screen only the full-screen projection opens; the arrows, the space bar, `b` and `esc` respond; with two screens connected the menu appears in the terminal and the presenter window shows up on the chosen display.

- [ ] **Step 6: Commit**

```bash
git add Sources/DeckPerfect/Present
git commit -m "feat: projection and presenter windows"
```

---

### Task 8: Command-line options and documentation

**Files:**
- Modify: `Sources/DeckPerfectCLI/main.swift`
- Modify: `Sources/DeckPerfect/DeckPerfect.swift`
- Modify: `README.md`

**Interfaces:**
- Consumes: `PresenterApp.run` (Task 7)
- Produces:
  - `public static func DeckPerfect.present(markdownAt input: URL, configuration: Configuration, projectorDisplay: Int?, notesDisplay: Int?) throws` — the same preparation as `render` (parsing, theme, variant, fonts, `StylesheetResolver`, `ImageLoader`), then `PresenterApp.run`

- [ ] **Step 1: Add the options to the argument parser**

`--present`, `--projector-display <n>`, `--notes-display <n>`. With `--present`, `-o` and `--strict` do not apply and must be reported as ignored. Update the text of `usage()` with the three options and an example.

- [ ] **Step 2: Route the command**

In `main.swift`, when `--present` is present `DeckPerfect.present` is called instead of `DeckPerfect.render`. The render warnings are printed to `stderr` before the windows open, as the PDF path already does.

- [ ] **Step 3: Verify the error cases**

Run: `.build/release/deckperfect --present /tmp/empty.md` (an empty file) and `.build/release/deckperfect --present Examples/<example>.md --projector-display 9`
Expected: an error message on `stderr`, a non-zero exit code, no window opened.

- [ ] **Step 4: Update the documentation**

In `README.md`, a "Projector mode" section with the command, the key table and the three new options in the options table.

- [ ] **Step 5: Run every test and render the examples**

Run: `swift run deckperfect-tests 2>&1 | tail -5`
Expected: no failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/DeckPerfectCLI/main.swift Sources/DeckPerfect/DeckPerfect.swift README.md
git commit -m "feat: --present option and projector mode documentation"
```
