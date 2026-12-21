# Doorway, Cube, CrossZoom and Dots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Four new projector-mode transitions — `doorway`, `cube`, `crossZoom`, `dots` — with Deckset's semantics (duration argument, forward-only, fade fallback).

**Architecture:** The parser gains four `TransitionKind` cases and a `forwardOnly` flag; `PresentationModel` drops forward-only transitions on any move that is not +1 slide; `ProjectorView` plays the effects with Core Animation on the existing `slideLayer`/`incomingLayer`, plus temporary effect sublayers that `restingState()` removes.

**Tech Stack:** Swift 5, AppKit, Core Animation, Core Image (`CIZoomBlur`). No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-18-doorway-cube-crosszoom-dots-design.md`

## Global Constraints

- macOS 13+, no external dependency, no network.
- Names are matched case-insensitively, like the existing ones: `doorway`, `cube`, `crossZoom` (also `cross-zoom`), `dots`.
- Duration in seconds; for these four a duration ≤ 0 produces a warning and uses `SlideTransition.defaultDuration`.
- Forward-only: the effect plays only when moving exactly one slide forward; otherwise the slide simply changes (`.none`), not a reversed effect.
- Unavailable effect (CrossZoom filter not creatable) → play as `fade`.
- Easing `easeInEaseOut`, as the existing transitions.
- Tests run with `swift run deckperfect-tests`; the test target imports `DeckPerfect` without `@testable`, so tests use public API only.
- Comments and identifiers in English, matching the surrounding prose-style doc comments.

## Review Focus

1. Presenter advances again while a Cube/Doorway is mid-animation → effect sublayers removed, the root layer is back to its three sublayers. (Test in Task 3.)
2. Going back over a slide declaring `cube` → no animation at all, not a reversed cube. (Test in Task 2.)
3. `--transition doorway(0.8)` as fallback → same forward-only rule. (Test in Task 2.)
4. `doorway(0)` / `dots(-1)` → warning, default duration, still the effect. (Test in Task 1.)
5. Window resize / screen change during an effect (`layout()` → `finishPending()`) → same cleanup as 1; covered by the same `restingState()` path, check by hand in Task 4.

---

### Task 1: Parse the four new transitions

**Files:**
- Modify: `Sources/DeckPerfect/Options/SlideTransition.swift`
- Test: `Sources/DeckPerfectTests/main.swift` (section `Transitions`)

**Interfaces:**
- Produces: `TransitionKind.doorway`, `.cube`, `.crossZoom`, `.dots`; `public var forwardOnly: Bool` on `SlideTransition` (true for those four).

- [ ] **Step 1: Write the failing tests** (after `"a value that is not a transition…"`)

```swift
t.test("doorway, cube, crossZoom and dots are recognised with their duration") {
    t.equal(transition("doorway(0.8)").kind, .doorway)
    t.close(transition("doorway(0.8)").duration, 0.8, 0.0001)
    t.equal(transition("cube(0.8)").kind, .cube)
    t.equal(transition("crossZoom(0.7)").kind, .crossZoom)
    t.equal(transition("CROSSZOOM").kind, .crossZoom)
    t.equal(transition("dots(0.7)").kind, .dots)
    t.isTrue(SlideTransition.parse("cube(0.8)").warning == nil, "no warning")
}

t.test("only the four new transitions are forward-only") {
    for name in ["doorway", "cube", "crossZoom", "dots"] {
        t.isTrue(transition(name).forwardOnly, name)
    }
    for name in ["fade", "zoom", "push", "reveal", "fadeThroughColor"] {
        t.isFalse(transition(name).forwardOnly, name)
    }
}

t.test("a zero or negative duration on the new transitions is reported and replaced") {
    for text in ["doorway(0)", "dots(-1)"] {
        let parsed = SlideTransition.parse(text)
        t.close(parsed.transition.duration, SlideTransition.defaultDuration, 0.0001)
        t.isTrue(parsed.warning != nil, "\(text) must be reported")
    }
}
```

- [ ] **Step 2: Run** `swift run deckperfect-tests` — expected: build error (`.doorway` unknown).
- [ ] **Step 3: Implement** — add the four cases (update the enum's doc comment: nine animations now), the `forwardOnly` property, the four names in `parse`'s `switch` (`"crossZoom"`, `"cross-zoom"` lowercased), and after the argument loop: if `forwardOnly && transition.duration <= 0`, set `defaultDuration` and the warning `"«\(text)»: the duration must be greater than zero — using \(defaultDuration)"`. Existing `fade(0)` behaviour unchanged.
- [ ] **Step 4: Run** `swift run deckperfect-tests` — expected: all pass.
- [ ] **Step 5: Commit** — `git commit -m "Transizioni: riconosce doorway, cube, crossZoom e dots"`

### Task 2: Forward-only selection, and the docs

**Files:**
- Modify: `Sources/DeckPerfect/Present/PresentationModel.swift:54-61`
- Modify: `README.md` (transitions table and paragraph after it), `Examples/demo.md` only if it already showcases transitions
- Test: `Sources/DeckPerfectTests/main.swift` (after `"backward plays the transition…"`)

**Interfaces:**
- Consumes: `SlideTransition.forwardOnly` (Task 1).

- [ ] **Step 1: Write the failing tests**

```swift
t.test("a forward-only transition plays advancing by one slide") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: cube(0.8)]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let before = model.position
    _ = model.handle(.forward)
    t.equal(model.transition(from: before, fallback: .none).kind, .cube)
}

t.test("going back over a forward-only transition changes slide without effect") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: cube(0.8)]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    _ = model.handle(.forward)
    let before = model.position
    _ = model.handle(.backward)
    t.equal(model.transition(from: before, fallback: .none).kind, .none)
}

t.test("the forward-only rule holds for the command-line fallback too") {
    let deck = parse("# One\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let fallback = SlideTransition.parse("doorway(0.8)").transition
    let start = model.position
    _ = model.handle(.forward)
    t.equal(model.transition(from: start, fallback: fallback).kind, .doorway)
    let second = model.position
    _ = model.handle(.backward)
    t.equal(model.transition(from: second, fallback: fallback).kind, .none)
}
```

- [ ] **Step 2: Run** `swift run deckperfect-tests` — expected: the backward tests FAIL (kind `.cube`/`.doorway` instead of `.none`).
- [ ] **Step 3: Implement** in `transition(from:fallback:)`: when `declared.forwardOnly` and `position.slide != previous.slide + 1`, return `.none`. Extend the doc comment with the rule.
- [ ] **Step 4: Docs** — README: four rows in the table (`doorway`: the old slide opens as two doors while the new one approaches, with a reflection; `cube`: slides rotate as faces of a cube; `crossZoom`: zoom blur with a dissolve; `dots`: the new slide appears through expanding dots — all with argument "duration"). After the table, one paragraph: they play only advancing one slide, going back the slide simply changes; a duration of zero is reported and replaced; CrossZoom falls back to `fade` where the blur filter is unavailable. Keep the seven-substituted paragraph as is.
- [ ] **Step 5: Run** `swift run deckperfect-tests` — all pass.
- [ ] **Step 6: Commit** — `git commit -m "Transizioni: le quattro nuove solo in avanti, documentazione"`

### Task 3: Cube and Doorway in ProjectorView

**Files:**
- Modify: `Sources/DeckPerfect/Present/ProjectorWindow.swift` (`show`, `restingState`, new `private var effectLayers: [CALayer]`)
- Create: `Sources/DeckPerfect/Present/ProjectorEffects.swift` — `extension ProjectorView` with the four effect functions (Task 3 and 4). To reach them, `slideLayer`, `incomingLayer`, `slideRect`, `generation`, `effectLayers`, `animate(generation:duration:_:)` and `animate(_:_:from:to:duration:)` go from `private` to internal (module-internal, nothing becomes public).
- Test: `Sources/DeckPerfectTests/main.swift` (new section `Projector effects`)

**Interfaces:**
- Produces, in `ProjectorEffects.swift`:
  - `func cube(to image: CGImage, transition: SlideTransition)`
  - `func doorway(to image: CGImage, transition: SlideTransition)`
  - `func addEffectLayer(_ layer: CALayer)` — adds to root and to `effectLayers`
- `show` dispatches on `transition.kind`; `restingState()` removes every layer in `effectLayers` from its superlayer, empties it, and resets `slideLayer.mask`, `slideLayer.filters`, `incomingLayer.mask`, `incomingLayer.filters` to `nil`.

- [ ] **Step 1: Write the failing test**

```swift
t.section("Projector effects")

func solidImage(_ gray: CGFloat) -> CGImage {
    let ctx = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(gray: gray, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
    return ctx.makeImage()!
}

t.test("an effect overtaken by the next slide leaves only the three base layers") {
    for name in ["cube", "doorway", "dots", "crossZoom"] {
        let view = ProjectorView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        view.show(solidImage(0.2))
        view.show(solidImage(0.5), transition: SlideTransition.parse("\(name)(0.8)").transition)
        view.show(solidImage(0.8))
        t.equal(view.layer?.sublayers?.count, 3, name)
        t.isTrue(view.layer?.sublayers?.allSatisfy { $0.mask == nil && ($0.filters ?? []).isEmpty } ?? false,
                 "\(name): no mask nor filter left behind")
    }
}
```

(`dots` and `crossZoom` pass trivially until Task 4 — they fall into the default fade path — and become real coverage there.)

- [ ] **Step 2: Run** `swift run deckperfect-tests` — expected: PASS already (no effect layers exist yet). This test is a regression guard: it must keep passing once Steps 3–4 add effect layers.
- [ ] **Step 3: Implement Cube** — a container `CATransformLayer` (via `addEffectLayer`) at `slideRect`, holding two image layers: outgoing at identity, incoming rotated +90° about y with its anchor on the shared right edge (translate `z = -width/2`, both faces placed on a cube of side `width`). Hide `slideLayer` and `incomingLayer` during the effect. Animate the container's `sublayerTransform`/`transform` from identity to a −90° y rotation about the cube centre, with perspective `m34 = -1 / (2.5 * width)` on the root's `sublayerTransform` set and reset by `restingState`. At the end `restingState()` shows the new image on `slideLayer`.
- [ ] **Step 4: Implement Doorway** — two layers with the outgoing image, `contentsRect` `(0,0,0.5,1)` and `(0.5,0,0.5,1)`, anchors on the outer edges, rotating to ±85° about y with the same perspective, opacity 1 → 0 in the last third. Incoming: a layer with the new image scaling 0.6 → 1; below it a reflection layer (the same image, `transform` scaled y −1, placed directly under the incoming frame) with a `CAGradientLayer` mask from 0.35 alpha to 0, sharing the scale animation and fading to 0 opacity by the end. Doors at `zPosition = 1`, incoming and reflection at 0.
- [ ] **Step 5: Run** `swift run deckperfect-tests` — all pass.
- [ ] **Step 6: Check by hand** — `swift run deckperfect Examples/demo.md --present --transition cube(0.8)`, then `doorway(0.8)`: advancing plays the effect, `←` changes slide at once, pressing `→` twice quickly does not leave fragments.
- [ ] **Step 7: Commit** — `git commit -m "Proiettore: transizioni cube e doorway"`

### Task 4: Dots and CrossZoom in ProjectorView

**Files:**
- Modify: `Sources/DeckPerfect/Present/ProjectorEffects.swift`, `Sources/DeckPerfect/Present/ProjectorWindow.swift` (dispatch in `show`; `layerUsesCoreImageFilters = true` in `init`)
- Test: the Task 3 test, now exercising both

**Interfaces:**
- Consumes: `addEffectLayer`, `effectLayers`, cleanup in `restingState()` (Task 3).
- Produces: `func dots(to image: CGImage, transition: SlideTransition)`, `func crossZoom(to image: CGImage, transition: SlideTransition)`.

- [ ] **Step 1: Implement Dots** — `incomingLayer` with the new image on top (`zPosition = 1`), masked by a layer holding circles centred on a grid of cells 1/16 of the slide width (square cells, enough rows to cover the height). Each circle is a `CALayer` with `cornerRadius = bounds.width / 2`, opaque background; animate `transform.scale` 0 → the factor that makes the circle cover its cell's diagonal (`sqrt(2)` times the cell over the initial diameter). Use one `CAReplicatorLayer` pair (x then y) to avoid thousands of layers.
- [ ] **Step 2: Implement CrossZoom** — create `CIFilter(name: "CIZoomBlur")`, `name = "zoom"`, `inputCenter` at the slide centre in layer pixels; if `nil`, call the existing fade path. Otherwise set it on both `slideLayer.filters` and `incomingLayer.filters`, animate `filters.zoom.inputAmount` 0 → 20 → 0 with a `CAKeyframeAnimation` on each, while opacity cross-fades as in `fade`.
- [ ] **Step 3: Run** `swift run deckperfect-tests` — the Task 3 test passes for `dots` and `crossZoom` too.
- [ ] **Step 4: Check by hand** — `swift run deckperfect Examples/demo.md --present --transition dots(0.7)`, then `crossZoom(0.7)`: the effect is visible, no fragment after a fast double `→`, resize the window mid-effect and the slide snaps in place.
- [ ] **Step 5: Commit** — `git commit -m "Proiettore: transizioni dots e crossZoom"`
