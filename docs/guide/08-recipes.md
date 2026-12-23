# Recipes

## Render every deck in a directory

```bash
for deck in talks/*.md; do
  deckperfect "$deck" -o "build/$(basename "${deck%.md}").pdf"
done
```

## A Makefile

```make
DECKS := $(wildcard talks/*.md)
PDFS  := $(patsubst talks/%.md,build/%.pdf,$(DECKS))

all: $(PDFS)

build/%.pdf: talks/%.md
	deckperfect $< -o $@ --strict

clean:
	rm -rf build

.PHONY: all clean
```

`--strict` makes `make` stop at the first deck with a problem. The PDF is still
written, so you can look at it, but `make` treats the target as failed: run
`make -k` to go on with the other decks.

Images and datasets a deck uses are not dependencies in this Makefile. Add them
by hand (`build/talk.pdf: talks/img/*.png`), or run `make -B` after changing
them.

## Fail a build on any problem

```bash
deckperfect talk.md --strict 2> warnings.txt || {
  cat warnings.txt
  exit 1
}
```

Remember that missing fonts count as problems: install them on the machine that
runs the check (next section), or the check fails for every deck in a theme that
needs them.

## Continuous integration on GitHub Actions

`deckperfect` needs macOS, so the job runs on a macOS runner:

```yaml
name: Decks
on: [push, pull_request]

jobs:
  render:
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4

      - name: Install deckperfect
        run: |
          brew tap sammyrulez/tap
          brew trust sammyrulez/tap
          brew install deckperfect
          deckperfect-fetch-fonts --install
          # 0.1.0: point at the bundled engines explicitly
          echo "DECKPERFECT_ENGINES=$(brew --prefix deckperfect)/libexec/Engines" >> "$GITHUB_ENV"

      - name: Render
        run: |
          mkdir -p build
          for deck in talks/*.md; do
            deckperfect "$deck" -o "build/$(basename "${deck%.md}").pdf" --strict
          done

      - uses: actions/upload-artifact@v4
        with:
          name: decks
          path: build/*.pdf
```

The loop stops at the first deck that fails `--strict`, because GitHub runs the
step's script with `bash -e`.

## Rebuild on every save

`deckperfect` has no watch mode of its own. With [`entr`](https://eradman.com/entrproject/)
(`brew install entr`):

```bash
ls talk.md img/* | entr -c deckperfect talk.md
```

Keep the PDF open in Preview, which normally picks up the new file when you
switch back to it.

## A speaker handout

```bash
deckperfect talk.md --notes -o talk-speaker.pdf
```

Every slide with notes is followed by a page with them. For notes written as
prose, put `paragraphs-as-presenter-notes: true` at the top of the deck: every
paragraph becomes a note instead of slide text.

## The same deck in two shapes

```bash
deckperfect talk.md -a 16:9 -o talk-wide.pdf
deckperfect talk.md -a 4:3  -o talk-43.pdf
```

Render both before a talk if you do not know the projector. Each shape uses its
own styles, so check the 4:3 version for overflowing slides:
`deckperfect talk.md -a 4:3 --strict`.

## Preview a deck in every theme as PDFs

```bash
for theme in plain dark ink zodiak folio signal rally; do
  deckperfect talk.md -t "$theme" -v 1 -o "preview/$theme.pdf"
done
```

Variant numbers differ between themes. Passing `-v 1` keeps the deck's own
variant number from leaking into themes that have fewer variants. To compare
interactively, `deckperfect talk.md --choose-theme` is faster.

## See exactly why a slide looks wrong

```bash
deckperfect talk.md --debug-frames -o debug.pdf
DECKPERFECT_DEBUG=1 deckperfect talk.md -o /dev/null 2> layout.txt
```

The first draws the frame of every block on the slides. The second writes, per
slide, the margins, the layout picked by the theme and the position and size of
every block.

## Check what a deck needs before presenting elsewhere

```bash
deckperfect --fonts | grep -v installed   # theme fonts not on this Mac
deckperfect talk.md --engines none        # how it looks without the engines
deckperfect talk.md --textbundle talk.textbundle   # carry the deck with its files
```
