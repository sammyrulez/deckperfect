# Troubleshooting

## Warnings

A warning never stops a render: the PDF is written, and the warning says what to
look at. With `--strict` any warning makes the command exit with 1.

| Warning | What it means | What to do |
|---|---|---|
| `slide N: the content overflows by X pt (autoscale off)` | The slide holds more than fits; the bottom is cut. | Cut content, split the slide, or add `[.autoscale: true]` to it (or `autoscale: true` at the top for every slide). |
| `slide N: the content overflows by X pt even after autoscale` | Even shrunk, it does not fit. | Split the slide. |
| `font not installed X → Y — system fallback` | The theme wants font X, which is not installed; Y is drawn instead. | Install the free fonts: `deckperfect-fetch-fonts --install`. See [Fonts](06-fonts-and-engines.md#fonts). |
| `font not installed X → Y` | You replaced X with `--substitute-font`. | Nothing, if Y is what you wanted. It still counts for `--strict`. |
| `font not installed X → system font (no known substitute)` | X is not installed and the catalogue has no stand-in for it. | Install X, or name a substitute with `--substitute-font`. |
| `images not found: a.png, b.png` | A path is wrong, or written relative to the wrong place. | Paths are relative to the Markdown file, not to where you run the command. Check spelling and case. |
| `unsupported resources: https://…` | A remote image. `deckperfect` never downloads. | Download the image next to the deck and link it locally. |
| `unknown document directive: «x» — line ignored` | A `key: value` at the top that is not a directive: a typo, or text that looks like one. | Fix the key. If the line is meant as text, put a blank line before it. |
| `slide N: internal link with no destination: «#x»` | `[…](#x)` points at an anchor no slide declares. The link is dropped from the PDF. | Add `<a name="x"/>` to the target slide, or fix the name. |
| `… engine not available — «file.js» is missing` | A formula, diagram, chart or code block needs a JavaScript engine that was not found. | See [Engines](06-fonts-and-engines.md#engines). With Homebrew 0.1.0, set `DECKPERFECT_ENGINES` (see the known issue there). |
| `unknown highlight.js theme: «x» — there are …` | `code-background: box(x)` or `window(x)` names a theme that does not exist. | Pick one of the names listed in the warning, e.g. `github-dark`, `nord`, `monokai`. |
| `frontmatter setting «x» is a list, not a value — ignored` | A YAML key holds a list (`theme: [Zodiak, 1]`). | Write it as a plain value: `theme: Zodiak, 1`. |
| `malformed YAML frontmatter (line N: …) — the block is kept as slide content` | The `---` block at the top is not valid YAML, so it is shown on the first slide. | Fix the line named; usually a value with `: ` inside that needs quotes. |
| `chart dataset not found, its reference is kept: «x»` | With `--textbundle`: a chart's `dataFile` does not exist. | Fix the path; the bundle is still written. |
| `image not found, its reference is kept: «x»` | With `--textbundle`: an image does not exist. | Fix the path; the bundle is still written. |
| `--projector-display, --notes-display and --transition only apply with --present: ignored` | Presentation options on a render. | Drop them, or add `--present`. |
| `-o/--output does not apply to --present: ignored` (also `--strict`, `--notes`, `--debug-frames`) | Render-only options on a presentation. | Drop them. |

Charts, diagrams and QR codes report their own errors (malformed JSON, missing
column, value of the wrong type, invalid Mermaid, text a QR code cannot hold).
The message names the problem; the slide shows it too, in place of the figure.

## Errors

An `error:` line means nothing was produced. The exit code is 2, except where
noted.

| Error | Cause |
|---|---|
| `file not found: /path/talk.md` | The input path is wrong. |
| `the input Markdown file is missing` | Options but no input file. |
| `unknown option: --x` | A typo in an option. `deckperfect --help` lists them all. |
| `-t requires a value` (and similar) | An option at the end of the line without its value. |
| `unknown theme 'x': the bundled themes are plain, dark, …` | `-t` with a name that is not bundled. For a theme file use `--theme-file`. |
| `--variant wants an integer ≥ 1, got 'x'` | `-v 0` or not a number. |
| `--aspect accepts 16:9 or 4:3, got 'x'` | Only those two shapes exist. |
| `--substitute-font wants 'Name=Substitute'` | The `=` is missing. |
| `--transition: unknown transition: «x» — no transition` | A name not in the [transition table](04-presenting.md#transitions). |
| `--textbundle wants a path ending in .textbundle, got '…'` | Name the output `something.textbundle`. |
| `--textbundle and --present cannot be used together` | One or the other. |
| `--choose-theme accepts only --preview-slides, -a, --engines, …` | An option the theme picker does not take. |
| `--preview-slides: slide N does not exist, the deck has M` | Slide numbers start at 1. |
| `--mcp accepts only --engines <dir> beside it, got 'x'` | Something else in the MCP client's `args`. |
| `cannot read … as UTF-8 text` | The deck is not a UTF-8 text file. Re-save it as UTF-8. |

With no arguments at all, `deckperfect` prints its help and exits with 1.

## Common surprises

**A word with underscores comes out in italics.** The Markdown parser treats `_`
like `*`: `does_not_exist` becomes *does* + italic *not* + *exist*. Put
identifiers in backticks: `` `does_not_exist` ``.

**`* text *` is not italic.** An opening `*` or `_` cannot be followed by a
space. Write `*text*`.

**Lines of a paragraph are not joined.** A line break in the source is a line
break on the slide. Put a sentence on one line if it should wrap on its own.

**Something after a list joins the last item.** A line without a list marker
right after a list continues the item above, even an image. Leave a blank line
between the list and what follows.

**A line after a quote became its author.** Any line starting with `--` after a
quote is read as its author. Put something else between them.

**The deck draws in `plain` although it names a theme.** The name in `theme:` is
not one of the bundled themes (maybe a theme from another app, or from your MCP
library). The command line does not warn about it. Check the spelling, or render
with `--theme-file`. The MCP server does warn about it.

**`-t` gave the wrong variant.** The deck's own `theme: Name, n` number still
applies after `-t`. Pass `-v` too. See [How the theme is chosen](03-themes.md#how-the-theme-is-chosen).

**A hex colour in YAML vanished.** In YAML frontmatter, `#` after a space starts
a comment: `background-color: #F7F4ED` is empty. Quote it:
`background-color: '#F7F4ED'`.

**The frontmatter shows up on the first slide.** The block between the `---`
lines is not valid YAML: a value with `: ` inside needs quotes
(`title: 'Q3: results'`). The `malformed YAML frontmatter` warning names the
line.

**A directive works on a slide but not at the top.** `[.hide-footer:]`,
`[.header-vertical-alignment:]`, `[.table-separator:]` and `[.code-highlight:]`
work only on a slide, in brackets. At the top they are reported as unknown.

**A directive has no visible effect.** Some are read but not implemented yet:
`uniform-column-scaling`, `pause-screen`, `time-budget` and others; see
[AUTHORING.md](../../AUTHORING.md#recognised-but-without-effect).
`slide-transition` and `build-lists` act only with `--present`.

**`--strict` fails only because of fonts.** Missing theme fonts are warnings,
even when you name the substitute. Install them, or use `plain`, `dark` or
`ink`, whose fonts ship with macOS.

**`--present` does nothing over `ssh`.** It needs the graphical session of the
user logged in at the Mac. The same goes for `--choose-theme`.

**`brew install` says the tap is untrusted.** Run `brew trust sammyrulez/tap`
once. See [Getting started](01-getting-started.md#with-homebrew).

## Getting more information

- `deckperfect --help`: every option.
- `--debug-frames` and `DECKPERFECT_DEBUG=1`: why a slide is laid out the way it
  is. See [Recipes](08-recipes.md#see-exactly-why-a-slide-looks-wrong).
- `deckperfect --fonts`: which fonts are needed and present.
- Issues and questions: <https://github.com/sammyrulez/deckperfect/issues>.
