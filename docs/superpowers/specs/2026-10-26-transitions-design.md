# Slide transitions in projector mode

**Date:** 26 October 2026
**Status:** implemented

## Intent

With no transition at all the presentation *slams* from one slide to the next, and
the effect is unprofessional. That is the problem, as stated by the author of the
project; the rest follows from there.

Projector mode (`--present`) had declared transitions a non-goal. This document
reintroduces them, limited and read from the Markdown.

## Goals

1. `deckperfect` really reads `slide-transition:` and `[.slide-transition: ...]`
   and honours what the deck says, instead of discarding it.
2. Five animations implemented: `fade`, `fadeThroughColor`, `zoom`, `push`,
   `reveal`, plus `none`.
3. The other seven named ones — `move`, `wipe`, `wipeFromCenter`, `barnDoor`,
   `flip`, `iris`, `spotlight` — do not derail the deck: they are read, reported
   and rendered as `fade`.
4. The documented argument grammar: duration in seconds, direction, colour, and
   the boolean values.
5. A command-line fallback (`--transition`) for the decks that declare none, so
   that the presentation stops slamming without touching the file.

## Non-goals

- **Transitions between build steps.** They are a distinct thing from
  `slide-transition`; between one step and the next nothing animates.
- **The other seven animations**, for real. They are accepted and substituted, not
  implemented.
- **A transition on the blackout** (`b`). The blackout is a switch, not an effect.
- **Transitions in the PDF**, or in a one-page-per-step export.

## Anti-goals

- **Stutters or waits during navigation.** It still holds: the transition works on
  bitmaps already cached in `SlideRasterizer`, it lays out nothing on the spot.
- **Regressions on the PDF path.** A directive that only concerns the presentation
  must not fail a `--strict` render: the transition warnings live in
  `SlideDeck.presentationWarnings`, separate from `warnings`, and only `--present`
  prints them.
- **External dependencies.** Only CoreAnimation, which is a system framework.

## Decisions

**Which transition is played.** The declared one is the transition a slide is
*entered* with. Going forward from A to B, B's applies; coming back from B to A,
B's applies, reversed. That way the return is the exact inverse of the way out, and
there is no ambiguity about which of the two slides is in charge.

**Where the logic lives.** Everything that can be decided without a screen — the
grammar of the directive, the effective direction, the geometry of the animation in
fractions of a slide, which transition a given move calls for — lives in
`SlideTransition` and in `PresentationModel.transition(from:fallback:)`, pure code
covered by tests. `ProjectorView` receives an already-resolved transition and runs
it.

**How it is drawn.** `ProjectorView` moves from a `draw(_:)` to three `CALayer`s:
the slide on screen, the one coming in, and the veil of `fadeThroughColor`. Outside
a transition the last two are hidden. The animations are explicit
(`CABasicAnimation`) with the final value already written into the model of the
layer, inside a `CATransaction` with implicit actions turned off.

**Interruptions.** The presenter moves faster than the animation: every transition
has a running number, a new one closes the previous immediately by taking it to its
destination, and completion blocks that have been overtaken do nothing.

**Change of geometry.** If the new bitmap has a different size from the old one —
projector unplugged, resolution changed — the switch is abrupt: the frames of the
animation would speak of a geometry that is no longer there.

**Default.** No transition. `--transition` changes it for the current deck.

## Left to the implementer

- The aesthetic values: default duration 0.3 s, the starting scale of the `zoom`
  (0.85 forward, 1.15 backward), the `easeInEaseOut` curve.
- That `horizontal` and `vertical` take the sense of moving forward
  (`rightToLeft` and `bottomToTop`).
