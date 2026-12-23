# Getting started

## Install

### With Homebrew

```bash
brew tap sammyrulez/tap
brew trust sammyrulez/tap
brew install deckperfect
```

- `brew tap` adds the repository that holds the formula. You do it once.
- `brew trust` is needed once per machine: Homebrew refuses to load formulae
  from third-party taps until you trust them. Without it, `brew install` stops
  with `Refusing to load formula sammyrulez/tap/deckperfect from untrusted tap`.
  Trust is stored for your user only, in `~/.homebrew/trust.json`.
- `brew install` puts the `deckperfect` command on your `PATH`, together with
  the JavaScript engines for formulas, code highlighting, diagrams and charts,
  and the font helper `deckperfect-fetch-fonts`.

Updates arrive with `brew upgrade deckperfect`. To remove everything:
`brew uninstall deckperfect`, then `brew untap sammyrulez/tap` if you want the
tap gone too.

### From source

```bash
git clone https://github.com/sammyrulez/deckperfect.git
cd deckperfect
swift build -c release
cp .build/release/deckperfect /usr/local/bin/
```

This needs the Swift toolchain; the Command Line Tools are enough
(`xcode-select --install`). A source build has no JavaScript engines. Fetch
them once and tell `deckperfect` where they are:

```bash
Scripts/fetch-engines.sh ~/deckperfect-engines
export DECKPERFECT_ENGINES=~/deckperfect-engines   # put this in ~/.zshrc
```

Without the engines everything still renders, with plainer output: see
[Fonts and engines](06-fonts-and-engines.md#what-happens-without-the-engines).

### Check the install

```bash
deckperfect --version     # 0.1.0
deckperfect --help        # the full list of options
```

## Optional: install the theme fonts

Most bundled themes ask for free fonts that macOS does not ship (Zodiak,
Newsreader, DM Sans, IBM Plex, …). Without them each theme falls back on a
similar macOS font and every render warns about it. To install them:

```bash
deckperfect-fetch-fonts             # Homebrew: show what would be installed
deckperfect-fetch-fonts --install   # download and install into ~/Library/Fonts
```

From a source checkout the same script is `Scripts/fetch-open-fonts.sh`. Details
in [Fonts and engines](06-fonts-and-engines.md#fonts).

## A first deck

Create `first.md`:

````markdown
theme: Zodiak, 2
slidenumbers: true
footer: My first deck

# [fit] Hello, deckperfect

---

# Why Markdown

- plain text, versioned with the rest of the project
- one file per talk
- a PDF that looks the same everywhere

^ Mention that the PDF is the hand-out too.

---

# Some code

```swift
let greeting = "Hello"
print(greeting)
```

---

> Simplicity is the ultimate sophistication.

-- Leonardo da Vinci
````

What is in it:

- The `key: value` lines at the top are **document directives**: the theme
  (Zodiak, second variant), slide numbers, a footer on every slide. The block
  ends at the first line that is not a `key: value` pair, here the header.
- `---` on a line of its own separates slides.
- `[fit]` grows a header until it fills the width of the slide.
- A line starting with `^` is a **presenter note**: it never shows on the
  slide.
- The quote's author goes on its own line, starting with `--`.

## Render it

```bash
deckperfect first.md
```

```
4 slides → /Users/you/first.pdf
```

The PDF is written next to the Markdown, with the same name. Open it with
`open first.pdf`. Use `-o` to write it somewhere else:

```bash
deckperfect first.md -o build/first.pdf    # build/ is created if missing
```

If the Zodiak fonts are not installed you will also see lines like these on
`stderr`:

```
warning: font not installed Zodiak → Didot — system fallback
hint: Scripts/fetch-open-fonts.sh --install installs the free substitutes
```

The PDF is still written: a warning never stops a render. (With Homebrew the
script in the hint is called `deckperfect-fetch-fonts`.)

## Try another look

```bash
deckperfect first.md -t folio -v 3       # Folio theme, third variant
deckperfect first.md -t dark -a 4:3      # dark theme, 4:3 slides
deckperfect first.md --choose-theme      # pick one by eye in a window
```

`-t` and `-v` override the `theme:` line for that render only; the file is not
changed. `--choose-theme` does change the file: it writes the `theme:` line for
the theme you pick. See [Themes](03-themes.md).

## Present it

```bash
deckperfect first.md --present
```

The deck opens full screen. `→` or the space bar advances, `←` goes back, `b`
blacks the screen, `esc` ends. With a second display attached, the projection
goes on one and a presenter view (current and next slide, clock, notes) on the
other. See [Presenting](04-presenting.md).

## Check it before you share it

```bash
deckperfect first.md --strict
echo $?        # 0 if there were no warnings, 1 otherwise
```

`--strict` still writes the PDF, but exits with code 1 when anything was
reported: overflowing slides, missing images or fonts, typos in directives,
broken internal links. It is the switch to use in scripts and CI; see
[Recipes](08-recipes.md).

## Where next

- The full Markdown syntax: [AUTHORING.md](../../AUTHORING.md).
- Example decks to copy from: `Examples/` in the repository (`demo.md` for the
  basics, `showcase.md` for the whole engine, `media.md` for images and
  columns, `plot-charts.md` for charts, `qr-codes.md` for QR codes).
