# The command line

```
deckperfect <input.md|input.textbundle> [-o output.pdf] [options]
deckperfect <input> --present [options]
deckperfect <input> --textbundle <out.textbundle> [--strict]
deckperfect <input> --choose-theme [--preview-slides n,n,n] [options]
deckperfect --fonts
deckperfect --mcp [--engines <dir>]
deckperfect --help | --version
```

## Modes

One executable, six modes. The mode is chosen by these flags, in this order of
precedence. The first one found wins, wherever it sits on the line:

| Flag | Mode | Output |
|---|---|---|
| `--mcp` | MCP server for AI assistants, on stdin/stdout | see [AI assistants](07-mcp.md) |
| `--choose-theme` | Theme picker window | writes `theme:` into the deck |
| `--fonts` | Font catalogue report | a table on `stdout` |
| `--textbundle <path>` | Pack the deck with its assets | a `.textbundle` directory |
| `--present` | Projector mode | windows on screen |
| *(none)* | Render | a PDF |

`--help` (`-h`) and `--version` print and exit with code 0. Run with no
arguments, `deckperfect` prints the help and exits with code 1.

The input is a Markdown file or a `.textbundle` directory, in which case its
`text.md` is read and its `assets/` are used. Paths in the deck (images,
datasets, `background-image`) are relative to the Markdown file, not to the
current directory.

## Options

### Output

| Option | Effect |
|---|---|
| `-o, --output <file>` | Where to write the PDF. Default: the input path with `.pdf` instead of its extension. Missing parent directories are created. An existing file is overwritten. |
| `--notes` | After each slide that has presenter notes, add a page with them. Slides without notes get no extra page. |
| `--debug-frames` | Draw the frame of every laid-out node, to see why a slide looks the way it does. |
| `--strict` | Exit with code 1 if anything was reported (see [Exit codes](#exit-codes)). The PDF is still written. |

### Look

| Option | Effect |
|---|---|
| `-t, --theme <name>` | A bundled theme: `plain`, `dark`, `ink`, `zodiak`, `folio`, `signal`, `rally`. Case and spaces are ignored. An unknown name is an error (exit 2). |
| `--theme-file <file>` | A theme in the JSON theme format (`.dstheme`). Wins over `-t` and over the deck's `theme:`. |
| `-v, --variant <n>` | The colour variant, counted from 1. A number beyond the theme's last variant uses the last one. |
| `-a, --aspect <16:9\|4:3>` | Force the slide shape, overriding the deck's `aspect-ratio:`. |
| `--autoscale` | Turn autoscale on for every slide: content that does not fit is shrunk until it does. |

`-t`, `--theme-file` and `-v` change only this render; the deck file is not
touched. How a theme is chosen, step by step, is in [Themes](03-themes.md#how-the-theme-is-chosen).

### Fonts and engines

| Option | Effect |
|---|---|
| `--substitute-font <from=to>` | Draw font `from` with font `to`. Repeatable. Both sides are font names as macOS knows them, e.g. `"Inter-Bold=Helvetica Neue Bold"`. Missing `=` is an error. |
| `--no-open-fonts` | Do not use the catalogue of free look-alikes: a missing font goes straight to the system font. |
| `--engines <dir>` | Where the JavaScript engines are. `--engines none` turns them all off, to see how the deck renders on a machine without them. |
| `--fonts` | Print the font catalogue and what is installed, then exit. Other arguments are ignored. |

See [Fonts and engines](06-fonts-and-engines.md).

### Presenting

These apply only together with `--present`. Without it they are ignored, with a
warning.

| Option | Effect |
|---|---|
| `--present` | Show the deck full screen instead of writing a PDF. |
| `--projector-display <n>` | The display for the projection, counted from 1 as in the menu `deckperfect` shows. |
| `--notes-display <n>` | The display for the presenter view. |
| `--transition <spec>` | The transition for slides that do not declare one, e.g. `fade`, `fade(0.5)`, `push(vertical, 0.4)`. An invalid spec is an error (exit 2). |

With `--present`, the options `-o`, `--strict`, `--notes` and `--debug-frames`
have no effect; each is reported on `stderr` as ignored. See
[Presenting](04-presenting.md).

### Sharing

| Option | Effect |
|---|---|
| `--textbundle <out.textbundle>` | Write a TextBundle instead of the PDF. The path must end in `.textbundle`; an existing bundle there is replaced. Cannot be combined with `--present`. `--strict` applies: missing files make it exit 1. |

See [Exporting and sharing](05-exporting-and-sharing.md#textbundle).

### Choosing a theme

| Option | Effect |
|---|---|
| `--choose-theme` | Open a window with the deck in every theme and variant; the one you pick is written into the deck. |
| `--preview-slides <n,n,n>` | Up to three slide numbers (from 1) to preview large. Default: chosen for you. |

Beside `--choose-theme` only `--preview-slides`, `-a`, `--engines`,
`--substitute-font` and `--no-open-fonts` are accepted. Anything else is an
error (exit 2). See [Themes](03-themes.md#choosing-a-theme-by-eye).

### AI assistants

| Option | Effect |
|---|---|
| `--mcp` | Run as a Model Context Protocol server on stdin/stdout. Only `--engines <dir>` may sit beside it; anything else is an error (exit 2). |

See [AI assistants (MCP)](07-mcp.md).

## What goes where

- **`stdout`** gets one line per successful action, so it can be parsed:
  - render: `4 slides → /path/talk.pdf`
  - TextBundle: `2 datasets, 5 images → /path/talk.textbundle`
  - theme picker: `theme: Folio, 3 → /path/talk.md`

  `--fonts`, `--help` and `--version` print their output there too. In `--mcp`
  mode `stdout` carries protocol messages only.
- **`stderr`** gets everything else, one message per line, prefixed by its
  kind:
  - `warning:` something to look at. The output was still produced.
  - `hint:` a suggestion that follows a warning.
  - `error:` the command did not do its job.

  Warnings tied to a slide name it: `warning: slide 2: the content overflows by
  42 pt (autoscale off)`. Slides are numbered from 1.

To keep the warnings and drop the rest: `deckperfect talk.md 2> warnings.txt`.
[Troubleshooting](09-troubleshooting.md) lists every warning.

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Done. Warnings may have been printed. |
| `1` | With `--strict`, at least one warning was printed; the PDF or TextBundle was still written. Also: run with no arguments; the theme picker could not write the deck (the file changed while the window was open). |
| `2` | Nothing was done: an unknown option, a missing or invalid value, an input that does not exist, an unreadable deck, an empty deck with `--present`, a display number that does not exist, `--textbundle` with `--present`. The reason is on `stderr` after `error:`. |

Closing the theme picker without choosing exits with 0 and leaves the deck as
it was. A deck with no slides renders as `0 slides` with exit code 0: check
the count on `stdout` if an empty file could reach your build.

What counts as a warning for `--strict`: everything printed with `warning:`.
That includes fonts that are not installed, even those you replaced with
`--substitute-font`: a deck in a theme whose fonts are missing fails `--strict`
until you install them (see [Fonts](06-fonts-and-engines.md#what-happens-when-a-font-is-missing)). Transition warnings are an exception: they appear only
with `--present`, where `--strict` does not apply.

## Environment variables

| Variable | Effect |
|---|---|
| `DECKPERFECT_ENGINES` | Directory of the JavaScript engines, used when `--engines` is not given. `none` turns them off. |
| `DECKPERFECT_THEMES_DIR` | The theme library of the MCP server. Default: `~/Library/Application Support/deckperfect/Themes`. The plain command line never reads the library. |
| `DECKPERFECT_DEBUG` | Set to any value: print the layout trace on `stderr`: per slide, the margins and the layout used, then the origin and size of every node. |
| `FONT_DEST` | For `fetch-open-fonts.sh` / `deckperfect-fetch-fonts` only: where to install the fonts instead of `~/Library/Fonts`. |

## Examples

```bash
# A PDF next to the deck, in its own theme
deckperfect talk.md

# Into a build directory, dark theme, second variant, shrink what overflows
deckperfect talk.md -o build/talk.pdf -t dark -v 2 --autoscale

# Speaker handout: slides plus a notes page after each slide that has notes
deckperfect talk.md --notes -o talk-notes.pdf

# A theme file you made, with a font swapped for one you have
deckperfect talk.md --theme-file ~/Themes/Mine.dstheme \
  --substitute-font "Inter-Bold=Helvetica Neue Bold"

# Present: projector on display 2, presenter view on display 1, fades
deckperfect talk.md --present --projector-display 2 --notes-display 1 \
  --transition "fade(0.4)"

# Fail the build on any problem
deckperfect talk.md --strict || exit 1
```

Quote transition specs with parentheses (`"fade(0.4)"`): `zsh` and `bash` would
otherwise read the parentheses themselves.
