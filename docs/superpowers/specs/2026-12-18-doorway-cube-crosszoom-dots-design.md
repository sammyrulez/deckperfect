# Doorway, Cube, CrossZoom and Dots transitions

**Date:** 18 December 2026
**Status:** design approved, to be implemented

## Intent

Parity with Deckset. Its latest release adds four transitions — `doorway`,
`cube`, `crossZoom`, `dots` — usable globally (`slide-transition:`) and per
slide (`[.slide-transition:]`), with a duration in seconds. deckperfect today
does not know these names and plays no transition at all for them.

The "timing controls for the whole presentation or individual slides" of the
release note already exist: the duration argument works in both places. Nothing
to add there.

## Behaviour, as Deckset documents it

- `doorway(0.8)`: the current slide opens as two doors while the next one
  approaches, with a reflection below.
- `cube(0.8)`: the slides rotate as faces of a cube.
- `crossZoom(0.7)`: a zoom blur combined with a dissolve.
- `dots(0.7)`: the next slide appears through expanding dots.
- They run **only when advancing to the next slide**. Going back, or moving by
  more than one slide, skips the effect: the slide simply changes.
- The duration must be greater than zero.
- If the effect is unavailable, a `fade` is used instead.

## Goals

1. `SlideTransition.parse` recognises the four names (case-insensitive, as the
   others) with a duration argument.
2. The four effects play in projector mode (`--present`).
3. Forward-only rule as above; `--transition` accepts the new names too.
4. README and AUTHORING document them; the test harness covers the parsing and
   the forward-only rule.

## Non-goals

- The seven transitions still substituted by `fade` (`move`, `wipe`,
  `wipeFromCenter`, `barnDoor`, `flip`, `iris`, `spotlight`). The user chose to
  stay on the release's scope.
- Transitions in the PDF, between build steps, on the blackout — unchanged from
  the 26 October spec.

## Anti-goals

- Stutters or waits during navigation (inherited from the 26 October spec).
- A new rendering pipeline (Metal, frame-by-frame Core Image) for four effects.

## Approaches

1. **Core Animation, extending `ProjectorView`** — chosen. Same layers and
   declarative animations as today, GPU-driven, no new dependency. Weak point:
   CrossZoom relies on a Core Image filter attached to a layer.
2. Core Image frame by frame, driven by a display link: total control, but
   hand-written CI kernels for cube and doors and a real risk of stutter.
3. Metal shaders ported from gl-transitions (where the four names come from):
   the most faithful, but a whole Metal pipeline for four effects.

## Design

**Model** (`SlideTransition.swift`): four new `TransitionKind` cases —
`.doorway`, `.cube`, `.crossZoom`, `.dots`. A property `forwardOnly` true for
them. A duration of zero or less on these four is a warning and falls back to
the default duration.

**Selection** (`PresentationModel.transition(from:fallback:)`): when the
resolved transition is `forwardOnly` and the move is not exactly one slide
forward, return `.none`.

**Animation** (`ProjectorView`), all on the existing `slideLayer` (outgoing) and
`incomingLayer`, plus temporary sublayers removed in `restingState()`:

- **Cube**: a container with `sublayerTransform.m34` for perspective; the two
  slides as adjacent faces (incoming rotated 90° about the y axis on the right
  edge); the container rotates −90° around the cube's centre.
- **Doorway**: the outgoing image split into two layers through `contentsRect`
  (left and right halves), each rotating outward on its outer edge with
  perspective; the incoming slide scales from ~0.6 to 1 behind them. The
  reflection is a vertically flipped copy of the incoming slide below it, with
  a gradient mask fading it out, sharing the same scale animation.
- **Dots**: the incoming slide on top, masked by a layer of circles on a grid;
  the circles' radius grows from 0 until they cover the slide.
- **CrossZoom**: dissolve as `fade`, plus `CIZoomBlur` on both layers with its
  amount animated up and down (`filters.<name>.inputAmount`), centred on the
  slide. Requires `layerUsesCoreImageFilters` on the view. If the filter cannot
  be created, the effect is played as `fade` (the documented fallback).

Easing: `easeInEaseOut`, as the existing transitions.

## Left to the builder

- Exact curve parameters (cube depth, door opening angle, incoming start scale,
  dots grid size, blur peak) — tuned by eye on `Examples/demo.md`.
- Whether to verify the animations with a test beyond the model and parser: the
  harness has no window server assumptions today; visual check by hand is
  acceptable.
