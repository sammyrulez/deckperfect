# Exporting and sharing

## PDF

The default output. One page per slide, each slide at its last build step.

```bash
deckperfect talk.md                    # talk.pdf, next to talk.md
deckperfect talk.md -o out/talk.pdf    # out/ is created if needed
```

What ends up in the PDF:

- **Text stays text.** It can be selected, searched and copied. Formulas,
  Mermaid diagrams, charts, QR codes and `.svg` images are vector drawings, so
  they stay sharp at any zoom.
- **Links work.** External links are clickable. Links between slides
  (`[see the details](#details)` pointing at `<a name="details"/>`) jump to the
  slide. A link to an anchor no slide declares is dropped from the PDF and
  reported, because it would make the file malformed.
- **Metadata.** `title:` in the deck becomes the PDF's title; the creator is
  `deckperfect`.
- **No hidden material.** `<!-- comments -->` never reach the PDF, and neither do
  presenter notes unless you ask for them.

### Page size and shape

Slides are 16:9 unless the deck says `aspect-ratio: 4:3`. `-a` overrides both:

```bash
deckperfect talk.md -a 4:3 -o talk-43.pdf
```

A 4:3 deck is not just narrower: the theme's 4:3 styles apply, with their own
sizes and margins.

### Presenter notes pages

```bash
deckperfect talk.md --notes -o talk-notes.pdf
```

After each slide that has notes (`^` lines, or every paragraph with
`paragraphs-as-presenter-notes: true`), a page with those notes is added. Slides
without notes are not followed by an empty page. It makes a good speaker
handout, or a script to rehearse from.

### Overflowing slides

A slide whose content does not fit is still drawn, cut at the bottom, and the
render warns:

```
warning: slide 2: the content overflows by 120 pt (autoscale off)
```

Fix it in the deck (cut content, or `[.autoscale: true]` on that slide), or
shrink every overflowing slide for one render with `--autoscale`. Autoscale
leaves slides that fit untouched.

## TextBundle

```bash
deckperfect talk.md --textbundle share/talk.textbundle
```

```
2 datasets, 5 images → /Users/you/share/talk.textbundle
```

A [TextBundle](http://textbundle.org) is a directory that holds a Markdown file
together with everything it refers to. It is the way to move a deck to another
machine, send it to someone or keep it in an archive without broken image
paths. `deckperfect` writes:

```
talk.textbundle/
  text.md         the deck, with its references rewritten
  info.json       TextBundle version 2
  assets/         the local images
  assets/plot-data/   the chart datasets (dataFile)
```

- Only the references to the copied files change in `text.md`; every other byte
  of the deck stays as it was.
- Remote URLs (`https://…`) are left as they are. `deckperfect` never downloads
  anything, and remote images are not drawn in the PDF either.
- A referenced file that does not exist cannot be copied. Its reference stays as
  it is and a warning names it:

  ```
  warning: image not found, its reference is kept: «missing.png»
  ```

  With `--strict` that makes the command exit with 1; the bundle is still
  written.
- The path must end in `.textbundle`. An existing bundle at that path is
  replaced.
- `--textbundle` cannot be combined with `--present`.

A TextBundle is also a valid input. Render it, present it or pick its theme like
a Markdown file:

```bash
deckperfect talk.textbundle -o talk.pdf
deckperfect talk.textbundle --present
deckperfect talk.textbundle --choose-theme     # writes into its text.md
```

Inside a bundle, a chart's `dataFile` that is not next to `text.md` is also
looked for in `assets/plot-data/` and `assets/`.

One limit: a chart written inside a quoted YAML value (`footer: '…'` or
`pause-screen: '…'` in the frontmatter) does not have its `dataFile` rewritten.
Put charts on regular slides.

## PNG images

The command line writes PDFs only. To get PNG files of single slides, of every
slide or of every build step, use the MCP server's `render_slide` and
`export_presentation` tools through an AI assistant: see
[AI assistants (MCP)](07-mcp.md). macOS can also turn a page of the PDF into an
image: `sips -s format png talk.pdf --out talk.png` converts the first page.
