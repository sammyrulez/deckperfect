# Fonts and engines

`deckperfect` draws everything itself, with two kinds of outside help: **fonts**
installed on the Mac, and **JavaScript engines** for formulas, code
highlighting, diagrams and charts. Both are optional. Without them a deck still
renders, with plainer output and a warning saying what is missing.

## Fonts

### What the themes ask for

`plain`, `dark` and `ink` use fonts that ship with macOS. `zodiak`, `folio`,
`signal` and `rally` use free families: Zodiak (Fontshare), Newsreader, DM Sans,
Space Grotesk, IBM Plex Sans and Mono, League Gothic, Barlow, Space Mono.
External theme files may ask for others.

To see what is needed and what is there:

```bash
deckperfect --fonts
```

```
Catalogue of free substitutes — 53 entries

theme family            free substitute           origin       licence             state
────────────────────────────────────────────────────────────────────────────────────────────
Alegreya Sans           Alegreya Sans             Google Fonts OFL-1.1             fallback → Optima
…
```

For each family a theme may ask for, the table gives the free font that stands
in for it, where it comes from, its licence, and its state on this Mac:
`installed`, `fallback → <macOS font>` or `absent`.

### Installing them

With Homebrew:

```bash
deckperfect-fetch-fonts                       # show what would be installed
deckperfect-fetch-fonts --install             # install the missing ones
deckperfect-fetch-fonts --install --only "Newsreader,DM Sans"
```

From a source checkout, the same script is `Scripts/fetch-open-fonts.sh`, with
the same options. (The `hint:` line printed by renders names the source-checkout
path even when you installed with Homebrew.)

- Fonts go into `~/Library/Fonts`. `--dest <dir>` or the `FONT_DEST` variable
  installs them elsewhere.
- Everything downloaded is free to install and use: OFL-1.1, Apache-2.0 or
  ITF-FFL-1.0. Nothing is downloaded until you add `--install`.
- `deckperfect` itself never downloads fonts. Only this script goes online, and
  only when you run it.

### What happens when a font is missing

For each font a theme asks for, `deckperfect` tries in order:

1. a substitution you gave with `--substitute-font from=to`;
2. the exact font, if installed;
3. the free family that stands in for it in the catalogue, if installed;
4. a macOS font of the same character (the *system fallback*);
5. the system font.

The weight and style in the name (`Inter-SemiBold`) are kept when the family
changes. Each step after the second is reported:

```
warning: font not installed Zodiak → Didot — system fallback
hint: Scripts/fetch-open-fonts.sh --install installs the free substitutes
```

A font replaced by `--substitute-font` is reported too, without the
`— system fallback` tail:

```
warning: font not installed Zodiak → Didot
```

Because they are warnings, missing fonts fail a `--strict` render, even when you
named the substitute yourself. For `--strict` to pass, the fonts the theme asks
for must be installed, or the deck must use a theme whose fonts ship with macOS
(`plain`, `dark`, `ink`). Use `--substitute-font` to choose *which* font stands
in, not to silence the warning:

```bash
deckperfect talk.md --substitute-font "Zodiak=Didot" \
  --substitute-font "DM Sans=Helvetica Neue"
```

`--no-open-fonts` skips step 3, so a missing font goes straight to the macOS
fallback. It is useful to see how a deck looks on a Mac without the free fonts.

Two families used by commercial themes, **Trim Mono** and **Trim Poster**, have
no free equivalent: `deckperfect` draws them with the look-alikes IBM Plex Mono
and Anybody.

## Engines

| Feature | Engine | File | Without it |
|---|---|---|---|
| `$$…$$` formulas | MathJax | `mathjax-svg.js` | the TeX source is shown as text |
| Code highlighting | highlight.js | `highlight.js`, `highlight-styles/` | a simpler built-in highlighter |
| ` ```mermaid ` diagrams | Mermaid | `mermaid.js` | the diagram definition is shown as code |
| ` ```plot ` charts | D3 + Observable Plot | `observable-plot.js` | the chart's JSON is shown as code |

Formulas and highlighting run in JavaScriptCore; diagrams and charts in an
off-screen WebKit view. Both are part of macOS. No page is loaded from the
network: the engines are local files.

### Where `deckperfect` looks for them

In this order, the first directory holding the file wins:

1. `--engines <dir>`;
2. the `DECKPERFECT_ENGINES` environment variable;
3. `Engines/` next to the executable (symlinks resolved);
4. `Engines/` at the root of a source checkout, for `swift run`;
5. `Engines/` in the current directory.

The Homebrew package installs them in
`$(brew --prefix deckperfect)/libexec/Engines`, next to the executable.

`--engines none` (or `DECKPERFECT_ENGINES=none`) turns them all off.

> **Known issue in 0.1.0.** When `deckperfect` is run by name through `PATH`
> (which is how you normally type it), step 3 looks in the wrong directory and
> the Homebrew engines are not found: formulas, diagrams and charts fall back
> to their source, with an `engine not available` warning. Until it is fixed,
> point at them explicitly, for example in `~/.zshrc`:
>
> ```bash
> export DECKPERFECT_ENGINES="$(brew --prefix deckperfect)/libexec/Engines"
> ```
>
> Running it with its full path (`/opt/homebrew/bin/deckperfect`) also works.
> The MCP server has the same problem: give it the directory in its arguments,
> as shown in [AI assistants (MCP)](07-mcp.md#register-the-server).

### Installing them for a source build

```bash
Scripts/fetch-engines.sh                       # into ./Engines
Scripts/fetch-engines.sh ~/deckperfect-engines # or anywhere
Scripts/fetch-engines.sh --list                # what it would download, from where
```

The script downloads pinned versions from the npm registry and GitHub and copies
their licences into `licenses/` next to them (BSD-3-Clause, MIT, Apache-2.0,
ISC). Pinned versions keep renders stable: a new major release of an engine
cannot change your slides without you noticing.

### What happens without the engines

Rendering never stops for a missing engine. Each feature falls back as in the
table above, and one warning per missing file says what to do:

```
warning: $$…$$ formulas: engine not available — «mathjax-svg.js» is missing.  Point at the directory with --engines, or put it in Engines/ next to the executable (see docs/guide/06-fonts-and-engines.md).
```

These warnings count for `--strict`.

### When an engine rejects something

A Mermaid definition with a syntax error, or a chart with malformed JSON, a
missing data file or column, does not stop the render either:

- a diagram shows its definition in a monospaced font;
- a chart is replaced by a figure that says what is wrong;

and the error goes to `stderr` as a warning (so `--strict` fails).
