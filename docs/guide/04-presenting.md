# Presenting

```bash
deckperfect talk.md --present
```

`--present` shows the deck on screen instead of writing a PDF. The slides are
drawn by the same layout and drawing code as the PDF, so what you project is
what you printed.

There is no separate app: for as long as the presentation lasts the command
becomes an application with windows, and when it ends you are back at the
prompt. It needs a screen and a logged-in graphical session; it does not work
over `ssh`.

## Displays

**One display:** the slides open full screen on it.

**Two or more:** the projection goes on one display and the **presenter view**
on another. The presenter view shows:

- the current slide;
- the next slide;
- a clock counting up from when the windows opened (`h:mm:ss`);
- the presenter notes of the current slide (the `^` lines).

Which display gets what:

1. With `--projector-display <n>` and `--notes-display <n>`, those. Displays are
   numbered from 1, in the order of the menu below.
2. Without them, run from a terminal, `deckperfect` lists the displays and asks.
   A wrong answer (not a number, a display that does not exist, the display
   already chosen) is refused with the reason and asked again, up to three
   times per question.
3. Without a terminal to ask on, the projection goes on the first display that
   is not the main one, and the presenter view on the main one.

A wrong number in the flags is not asked again: `deckperfect` exits with code 2
and opens nothing.

```bash
deckperfect talk.md --present --projector-display 2 --notes-display 1
```

## Keys

| Key | Effect |
|---|---|
| `→`, space bar | Next build step; after the last step, next slide |
| `←` | Previous step or slide |
| `b` | Black screen; `b` again or an arrow key brings the slide back |
| `esc` | End the presentation |

There is no ⌘Q. To leave, press `esc`, or ⌃C in the terminal.

## Build steps

A slide can reveal its content in steps. There are two kinds:

**Lists.** With `build-lists: true` at the top of the deck, or
`[.build-lists: true]` on one slide, list items appear one at a time, nested
items included. The first step shows the slide with every item hidden.

```markdown
[.build-lists: true]

# Three reasons

- it is plain text
- it is versioned
- it renders the same everywhere
```

**Code.** Several `[.code-highlight:]` lines in a row before a code block make a
sequence: each step highlights the lines it names and dims the others.

````markdown
[.code-highlight: 1]
[.code-highlight: 2-3]
[.code-highlight: all]
```swift
let a = 1
let b = 2
print(a + b)
```
````

Space is reserved from the start, so nothing moves as items appear, and the
autoscale stays the same across steps. The PDF has no steps: it shows each slide
at its last step.

## Transitions

A transition plays when you move to another slide. Declare it for the whole deck
at the top:

```markdown
slide-transition: fade(0.5)
```

or for one slide, where it is the transition that slide is *entered* with:

```markdown
[.slide-transition: push(vertical, 0.4)]
```

Or give one from the command line to every slide that declares none, without
editing the deck:

```bash
deckperfect talk.md --present --transition "fade(0.4)"
```

| Name | Effect | Arguments |
|---|---|---|
| `fade` | Cross-fade | duration |
| `fadeThroughColor` | Through a solid colour, black by default | duration, colour |
| `zoom` | The new slide arrives scaled | duration |
| `push` | The new slide pushes the old one out | duration, direction |
| `reveal` | The old slide slides away and uncovers the new one | duration, direction |
| `doorway` | The old slide opens as two doors | duration |
| `cube` | The slides turn as faces of a cube | duration |
| `crossZoom` | Zoom blur with a dissolve | duration |
| `dots` | The new slide appears through growing dots | duration |
| `none`, `false` | No transition (the default) | — |

Arguments go in parentheses, separated by commas, in any order:

- a number is the duration in seconds (default 0.3);
- a direction: `horizontal`, `vertical`, `leftToRight`, `rightToLeft`,
  `topToBottom`, `bottomToTop`;
- a colour, for `fadeThroughColor`: `fadeThroughColor(#101010)`.

`slide-transition: true` means `fade`.

Rules worth knowing:

- Going back plays the transition in reverse. `doorway`, `cube`, `crossZoom`
  and `dots` are the exception: they play only when advancing one slide, and
  going back simply switches.
- Those four need a duration above zero; `cube(0)` is reported and uses the
  default.
- `crossZoom` becomes `fade` where the blur filter is not available.
- Nothing animates between the build steps of one slide.
- `b` (black screen) is always instant.
- `move`, `wipe`, `wipeFromCenter`, `barnDoor`, `flip`, `iris` and `spotlight`
  are understood but drawn as `fade`, with a warning.
- Transition warnings appear only with `--present`. The PDF ignores
  transitions, so they never fail a `--strict` render.

## Live charts

While presenting, the data files of the charts (`dataFile` in a `plot` block)
are watched. Edit, replace or remove one and the slides that read it are redrawn
at once; a line on `stderr` says what changed. A removed file shows the chart's
error figure until the file comes back.

The Markdown itself is not reloaded: to see edits to the deck, end the
presentation and start it again.

## Options that do not apply

`-o`, `--strict`, `--notes` and `--debug-frames` have no effect with
`--present`; each is reported on `stderr` as ignored. `--textbundle` cannot be
combined with it at all (exit 2).

Everything else applies: `-t`, `-v`, `--theme-file`, `-a`, `--autoscale`,
`--substitute-font`, `--no-open-fonts`, `--engines`.

## Before you go on stage

- Run `deckperfect talk.md --strict` first. Warnings about the deck (overflowing
  slides, missing images, broken links) are printed before the first window
  opens, and they are easier to read in a quiet terminal.
- Install the theme fonts on the presenting machine, or the slides will use the
  fallback fonts.
- If the projector is unplugged or its resolution changes while presenting, the
  slides adapt at once, without animation.
- Presenting from an AI assistant is possible too: the MCP server starts and
  drives a presentation step by step. See [AI assistants](07-mcp.md#presenting).
