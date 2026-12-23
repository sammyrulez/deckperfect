# deckperfect user guide

`deckperfect` turns a Markdown file into a presentation: a PDF to hand out, a
full-screen show with a presenter view, or a TextBundle to share. This guide
covers how to *use* it, from the first install to running it in CI. For the
Markdown a deck is written in, syntax by syntax, see
[AUTHORING.md](../../AUTHORING.md).

Everything here describes version **0.1.0** and was checked against the
program's actual output.

## Contents

1. [Getting started](01-getting-started.md): install, write a first deck, render
   it, look at it, present it.
2. [The command line](02-command-line.md): every mode and option, what goes to
   `stdout` and `stderr`, exit codes, environment variables.
3. [Themes](03-themes.md): the seven bundled themes and their variants, how a
   theme is chosen, picking one by eye, external theme files.
4. [Presenting](04-presenting.md): the projector mode, displays, keys, build
   steps, transitions, live charts.
5. [Exporting and sharing](05-exporting-and-sharing.md): PDF, presenter notes
   pages, aspect ratio, TextBundle.
6. [Fonts and engines](06-fonts-and-engines.md): the free font catalogue, font
   substitution, the JavaScript engines behind formulas, highlighting, diagrams
   and charts.
7. [AI assistants (MCP)](07-mcp.md): connecting `deckperfect --mcp` to Claude
   Code, Claude Desktop or another MCP client, and what the assistant can do.
8. [Recipes](08-recipes.md): Makefiles, CI, batch renders, handouts.
9. [Troubleshooting](09-troubleshooting.md): every warning and error, what it
   means and how to fix it.

## At a glance

```bash
deckperfect talk.md                       # write talk.pdf
deckperfect talk.md --strict              # same, but fail on any warning
deckperfect talk.md --present             # present on screen
deckperfect talk.md --choose-theme        # pick a theme in a window
deckperfect talk.md --textbundle out.textbundle   # pack deck + assets
deckperfect --fonts                       # which fonts the themes need
deckperfect --mcp                         # serve AI assistants over MCP
```

## Requirements

- macOS 13 (Ventura) or later, Apple silicon or Intel.
- A graphical session for `--present` and `--choose-theme`. Rendering a PDF,
  writing a TextBundle and the MCP server work without one, over `ssh` too.
- No network: `deckperfect` never opens a connection while rendering. Remote
  images are not downloaded, and only the two helper scripts (`fetch-engines.sh`,
  `fetch-open-fonts.sh`) go online, when you run them yourself.
