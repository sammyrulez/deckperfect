# Projector mode for deckperfect

Date: 2026-10-26

## Intent

`deckperfect` today is an offline renderer: Markdown in, PDF out. The PDF can be
projected, but presenting for real would mean opening it in Preview, sending it
full screen, and giving up the presenter notes — which the PDF can only hold as
interleaved pages, useless during a talk.

Projector mode closes that gap: from the same Markdown, the same rendering engine,
but on screen and in real time. The slide on the projector; on the laptop a
presenter window with the current slide, the next one, the notes and a clock.

The reason is concrete: whoever uses `deckperfect` writes the talk in Markdown and
wants to present it without going through the application this project replaces.
Without projector mode the replacement stays partial.

## Goals

1. A command that opens the deck full screen on the display chosen for projection.
2. With two or more displays connected, a textual menu in the terminal asking which
   display is the projection one and which the notes one.
3. On the secondary display, a window with: the current slide, the next slide, the
   presenter notes of the current slide, and a clock counting up.
4. With a single display connected, only the full-screen projection window and no
   menu.
5. Keyboard navigation: right arrow and space bar advance, left arrow goes back,
   `b` blacks the screen out, `esc` quits.
6. Build steps advance one at a time, with the semantics described below.
7. The slides on screen have the same typographic output as the PDF: the same
   parser, the same stylesheet, the same layout engine.

## Non-goals

- **Hot reload.** The deck is read once, kept in memory, and closed to be reopened
  after an edit. Decided explicitly.
- **Extending build steps beyond lists and code.** Revealing images, paragraphs or
  other blocks one at a time was considered and dropped: it stays simple.
- **Animated transitions** between slides or between steps (`slide-transition`). *Superseded*: five slide transitions
  were added afterwards, see `2026-10-26-transitions-design.md`. The ones between
  steps stay out.
- **Pause screen** (`pause-screen`, `pause-screen-image`, `pause-screen-text`).
- **A countdown on `time-budget`.** The clock counts up and that is all.
- **Pointer, remote control, AppleScript control, export of one PDF page per build
  step.**

## Anti-goals

Things that would make the feature a failure even if technically complete:

- **Output different from the PDF.** If the projected slide is not the same thing
  that comes out of the PDF render — fonts, spacing, autoscale, colours — projector
  mode becomes a second engine to keep aligned, and the project has lost.
- **Stutters or waits during navigation.** An advance that makes the presenter wait
  because the slide is laid out on the spot is worse than not having the feature.
- **External dependencies or network access.** The project has none and must not
  acquire any: system frameworks only.
- **A TUI menu that gets in the way when it is not needed**, for example with a
  single display or when the choice has already been made.

## Constraints

- macOS 13+, Swift 5.9, SwiftPM. No external dependency, no network.
- The existing architecture is reused: `DeckParser`, `StylesheetResolver`,
  `SlideLayout`, `ImageLoader`, the engines in `Sources/DeckPerfect/Engines`.
- The drawing code today lives inside `PDFRenderer` and is private and tied to the
  PDF context (`draw(_:slide:anchors:)`, `drawBackground`, `stroke`). It has to be
  extracted into a drawer that accepts any `CGContext`, so that PDF and screen
  share the same code. It is the main structural work of this feature.
- Build steps do not exist in the model today: they are
  unsupported and `build-lists` is "read but meaningless in a static PDF". They
  must be introduced into the parser and into the layout path.
- The mixture of a command-line executable and an AppKit interface has to be
  handled: the process must become an application with `NSApplication` only while
  presenting, staying an ordinary terminal tool in every other case.

## The decisions already taken

### How it is invoked

The command takes the Markdown as a parameter, like the render. The form is
`--present` (my choice, see below), and the render options that make sense on
screen apply: theme, variant, aspect ratio, autoscale, font substitutions. `-o` and
`--strict` do not apply.

### Choosing the displays

When the Mac has two or more displays, before opening any window the command prints
the list of displays in the terminal and asks two things: which to use for the
projection and which for the notes. The menu is textual, in the terminal the
command was launched from. With a single display nothing is asked and only the
projection opens.

Two explicit options — `--projector-display` and `--notes-display` — skip the menu.
They serve for presenting from an editor, a script or a Makefile, where the menu
cannot be answered. If the options are missing, there are two or more displays and
the terminal is not interactive, the command chooses by itself without failing:
projection on the display that is not the main one, notes on the main one. No
choice is saved between runs: no preferences file.

### Different aspect ratios between deck and screen

A 16:9 deck on a 16:10 or 3:2 panel fits entirely, with **black** bars at the sides
or above and below. No fill with cropping: the projected slide stays the same thing
that comes out of the PDF.

### How it is installed

It stays what it is today: a single executable to copy into `/usr/local/bin`. No
`.app` bundle, no extra installation script. The process gets keyboard focus and
full screen with `NSApplication.setActivationPolicy(.regular)`.

### The notes window

Four elements, on the secondary display (typically the laptop screen):

- the current slide, as it appears on the projector, at the current step;
- the next slide;
- the presenter notes of the current slide — the ones the parser already collects
  in `Slide.presenterNotes`;
- a clock counting up.

The arrangement of the four elements is left to the builder.

### The keyboard

| Key | Effect |
|---|---|
| `→`, space bar | next step; once the steps are done, next slide |
| `←` | back, symmetrically |
| `b` | black screen |
| `esc` | quits the presentation |

### The build steps

Two things are buildable, and only those:

1. **Lists**, when `build-lists: true` is in the preamble of the document. The items
   appear one at a time. The slide directive `[.build-lists: false]` turns it off on
   a single slide, and vice versa.
2. **Progressive code highlighting**, with `[.code-highlight: ...]` repeated: every
   directive is a step, and the lines that are not highlighted stay dimmed instead
   of disappearing — the behaviour `CodeHighlighter` already implements for the PDF.

Everything else on the slide is present from the first step.

#### How the steps fit into the engine

This is the new part of the model, and the rest of the document rests on it. The
rules, decided by me where the conversation did not reach, are marked below.

**The space is reserved, the layout happens once.** A slide produces a single
`SlideLayoutResult`: the layout sees all the content, built or not. A step is a
visibility mask over that result, not a new layout. So the items do not move as
they appear, the autoscale does not change scale from one step to the next, and the
overflow warning is computed once. It is the direct reading of the anti-goal about
output identical to the PDF, and it keeps the step model *below* `SlideLayout`
rather than above it.

**Granularity of lists.** With the build on, the first step of the slide shows no
item: the rest of the slide appears, and the first item arrives with the next
advance. Every list line is a step, nested items included, which do not arrive
together with their parent. Bulleted and numbered behave the same way. If there are
several lists on one slide — even inside different `[.column]`s — the steps follow
document order, they do not proceed in parallel across the columns.

**`[.code-highlight:]` binds to the code block that follows it.** Today the parser
keeps it as a slide option (`SlideOptions.codeHighlightLines`) and the last
directive overwrites the previous ones, applying to every block on the slide. It
has to move to block level: the directives preceding a code block form the sequence
of steps of *that* block. The first step already applies the first directive —
there is no initial step without highlighting. The tokens `all` and `none`, which
`Options.lineRanges` discards today, become real steps: both render the block with
no dimmed lines.

**Different sequences on the same slide are chained** in document order: first the
build of the list that comes first is exhausted, then that of the code block that
comes after. Never in parallel.

**The PDF does not change.** The static state of a slide is its last step: with
lists, every item visible; with code, the last directive applied — exactly what the
PDF produces today, where the last directive wins. No existing deck must render
differently after this work, and that is a check to run over the `Examples`.

## What is left to the builder

- How the shared drawer is extracted from `PDFRenderer` and what shape its
  interface takes.
- How the pre-rendered deck sits in memory, and at what resolution: it must be
  chosen so that a change of display or resolution does not degrade the projection.
- The internal arrangement of the notes window and its appearance.
- How the steps are structured in the model (a list of steps per slide, with the
  content each one makes visible) and where they slot in between parser and layout.
- The exact shape of the TUI menu.
- The treatment of the notes window while the projection is blacked out.
- How the process moves from terminal tool to AppKit application.
- Where the new files live inside `Sources/DeckPerfect`, and the test coverage in
  the existing harness — in particular for the build steps, which are pure logic
  and should be tested without opening windows.

## Choices I made, to be reviewed

These were not discussed: I decided them because a sensible builder would decide
them anyway, and changing them changes nothing of substance.

- **The name of the option is `--present`.**
- **The clock starts when the windows open** and never resets: no reset key, which
  was not asked for.
- **The blackout only concerns the projection**; the notes window stays lit, or the
  presenter loses the thread at exactly the moment they are speaking off the cuff.
- **The slides are all laid out at startup**, before the windows open, to honour the
  anti-goal about stutters. The initial wait is acceptable; during the talk it is
  not.
- **The render warnings** (missing fonts, images not found, engines absent) are
  printed to the terminal before the windows open, as the PDF render already does,
  and do not appear in the windows.
- **Everything is laid out at startup, little is rasterised.** The layout of every
  slide happens before the windows open — that is where the slow engines are, the
  Mermaid `WKWebView` and the three JavaScriptCore engines. The conversion to
  bitmaps at the resolution of the display happens instead over a sliding window
  around the current slide: a long deck with builds at 4K would otherwise be
  several gigabytes of images. The reference is a deck of a hundred or so slides
  that opens in a few seconds.
- **If the topology of the displays changes** — projector unplugged, resolution
  changed, a screen going to sleep — the presentation does not stop: the windows
  move to the remaining displays and the bitmaps are redone at the new resolution.
  That is why the layout results stay in memory independent of the resolution.
- **On the last slide** the next-slide frame stays empty and says the deck is over.
- **The blackout is cleared** with `b` or with any navigation key, which goes back
  to the slide you were on.
- **The build step rules listed above** — a first step with no items, nested items
  with steps of their own, chaining in document order, `all` and `none` as steps, no
  initial step without highlighting — are mine, chosen for consistency.
