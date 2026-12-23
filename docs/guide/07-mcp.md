# AI assistants (MCP)

```bash
deckperfect --mcp
```

With `--mcp`, `deckperfect` becomes a local
[Model Context Protocol](https://modelcontextprotocol.io) server on
stdin/stdout. An AI assistant connected to it (Claude Code, Claude Desktop,
Codex or any client of local stdio MCP servers) can then open your decks,
check them for problems, look at slides as images, export them, work on themes
and run the presentation for you.

The server runs on your Mac, with your permissions, and reads and writes only
the files the assistant names. It does not open network connections.

## Register the server

**Claude Code:**

```bash
claude mcp add deckperfect -- deckperfect --mcp
```

**Clients configured with JSON** (Claude Desktop's
`claude_desktop_config.json`, a project's `.mcp.json`, …):

```json
{
  "mcpServers": {
    "deckperfect": {
      "command": "deckperfect",
      "args": ["--mcp"]
    }
  }
}
```

Desktop apps often do not see your shell's `PATH`. If the client says it cannot
find `deckperfect`, use the full path: `/opt/homebrew/bin/deckperfect` on Apple
silicon, `/usr/local/bin/deckperfect` on Intel, or `.build/release/deckperfect`
in a source checkout.

**Engines.** In 0.1.0 the server does not find the Homebrew engines on its own
(see the [known issue](06-fonts-and-engines.md#where-deckperfect-looks-for-them)).
Pass their directory, so formulas, diagrams and charts render:

```bash
claude mcp add deckperfect -- deckperfect --mcp \
  --engines /opt/homebrew/opt/deckperfect/libexec/Engines
```

```json
"args": ["--mcp", "--engines", "/opt/homebrew/opt/deckperfect/libexec/Engines"]
```

On Intel Macs the prefix is `/usr/local` instead of `/opt/homebrew`.
`brew --prefix deckperfect` prints the right one. `--engines` is the only option
accepted beside `--mcp`; anything else stops the server with an error, so a typo
in a configuration does not pass unnoticed.

To check the connection, ask the assistant to call `get_app_info`. It answers
with the version, the theme library location and, under `engines`, which
engines it found.

## What to ask

You talk to the assistant; it picks the tools. Some requests that work well:

- *"Open ~/talks/talk.md with deckperfect and check it for warnings."*
- *"Which slides overflow? Fix them without cutting content."*
- *"Render slide 3 as a PNG and tell me if the chart is readable."*
- *"Show me my deck in every theme, then set the one I pick."*
- *"Export every build step of slide 5 as PNG into ~/Desktop/steps."*
- *"Make a copy of the Folio theme with a dark green background and call it
  Forest."*
- *"Find the documentation for presenter notes."*
- *"Start the presentation and go to slide 7."*

A good loop while writing: edit the Markdown, then ask the assistant to inspect
the deck and render the slides you changed. The server re-reads the file when it
changes, so there is no need to reopen it.

## The tools

### Documents

| Tool | What it does |
|---|---|
| `open_document` | Opens a deck by path (absolute, or relative to the server's working directory) and returns a `documentID` for the other tools. |
| `get_document_state`, `close_document` | The state of an open deck; closing it. |
| `inspect_slides` | Per slide: title, build steps, presenter notes, warnings; plus the warnings of the whole document. |
| `inspect_slide_content` | The parsed content of one slide: blocks, columns, images, notes, footer, options, and what each build step reveals. |
| `inspect_slide_layout` | Whether each slide fits, whether autoscale shrank it, and optionally the frame of every node. |
| `read_slide_source` | The Markdown of each slide, with its line range in the file. |

Slides are numbered from 1, as on the command line.

### Rendering and export

| Tool | What it does |
|---|---|
| `render_slide` | One slide, at any build step, as a PNG of the width you ask for. |
| `render_markdown` | A Markdown snippet as a one-slide PNG, without a file: useful to try a layout. Optional theme, aspect ratio and asset directory. |
| `export_presentation` | All slides or one, final frames or every build step (at most 1000 frames), as PNG files in a new directory or as a PDF with one slide per page. |

Rules shared by these tools:

- PNGs are up to 8192 pixels wide; the height follows the deck's aspect ratio.
- The output directory, or PDF file, is created in one go. Its parent directory
  must already exist.
- An existing output is replaced only when the call says `overwrite: true`.
- Relative paths are resolved against the server's working directory.

### Themes

| Tool | What it does |
|---|---|
| `list_themes`, `inspect_theme` | The bundled themes and your library, with palettes and resolved styles. |
| `preview_themes` | Your deck's own slides in every theme and variant, as one labelled image grid (`Folio 3`, `Signal 2`, …) to choose from. |
| `set_document_theme` | Writes `theme: Name, n` into the deck. It refuses if the file changed since the preview. |
| `apply_theme` | Uses a theme for this session only, without touching the file. A `theme:` line in the deck still wins. |
| `create_theme` | Clones a theme into the library under a new name; with a variant, the copy keeps that variant only. The copy is not applied to any deck. |
| `customize_theme` | Changes colours, fonts, scales and styles of a library theme. |
| `rename_theme`, `remove_theme` | Renames or deletes a library theme. |

`set_document_theme` is the only tool that edits your Markdown.

The library is a directory of `.dstheme` files,
`~/Library/Application Support/deckperfect/Themes` unless
`DECKPERFECT_THEMES_DIR` says otherwise. Bundled themes are read-only:
customising one starts with `create_theme`. Inside the server a deck's `theme:`
may name a library theme; a library theme with a comma in its name, or a name
that clashes with another theme, is written by its identifier instead.

The plain command line does not read the library. To render a library theme
from a terminal, pass its file with `--theme-file`.

### Fonts

| Tool | What it does |
|---|---|
| `list_fonts`, `inspect_font` | Installed font faces by exact PostScript name, with their traits. |
| `list_font_substitutes` | The free-font catalogue and its state on this Mac, as `deckperfect --fonts`. |

### Presenting

| Tool | What it does |
|---|---|
| `start_presentation` | Starts the projector mode, full screen, from the document's current position, optionally on chosen displays. One presentation at a time. |
| `navigate_presentation` | `next` / `previous` (build steps included), `next_slide` / `previous_slide`, `first`, `last`, `go_to_slide`. Without a running presentation it moves the position the next one starts from. |
| `stop_presentation` | Ends it. |

The presentation runs as a separate `deckperfect` process. `esc` on the
keyboard still ends it, and it closes when the assistant disconnects. Only the
full-screen mode is available.

### Documentation

| Tool | What it does |
|---|---|
| `search_documentation`, `read_documentation` | Search and read this guide, `AUTHORING.md` and `README.md`, which are built into the executable, section by section. They are also exposed as `deckperfect://docs/…` resources. |
| `get_app_info` | Version, supported protocol versions, theme library location, engines found. |

## Logs

`stdout` belongs to the protocol. Warnings and logs go to `stderr`, which MCP
clients keep in their log files. The first line is always:

```
deckperfect 0.1.0: MCP server on stdio
```

From a source checkout, `Scripts/mcp-smoke.sh` runs a complete session against
the built executable, to check that the server works outside any client.
