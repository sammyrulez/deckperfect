# MCP server — design

## Intent

Deckset's release notes:

> Connect compatible AI assistants through MCP on macOS 13 or later to search
> help, open presentations, inspect slide content, builds, warnings and layout,
> and browse themes and installed fonts.
>
> Use MCP to control presentations, customize themes, render Markdown or
> individual slides, and export slides and builds as PNG images or PDF.

`deckperfect --mcp` turns the executable into a local Model Context Protocol
server speaking JSON-RPC 2.0 over stdio, so that Claude Code, Claude Desktop,
Codex or any other stdio MCP client can drive the engine: open decks, inspect
them, render them, manage themes, browse fonts, read the documentation and run
the projector mode.

## Goals

- `deckperfect --mcp` starts the server; without the flag the CLI behaves
  exactly as before (no other option, no output, no exit code changes).
- MCP implemented from scratch, no dependency: newline-delimited JSON-RPC 2.0
  on stdin/stdout, `initialize` with protocol version negotiation
  (`2025-06-18`, `2025-03-26`, `2024-11-05`), `notifications/initialized`,
  `ping`, `tools/list`, `tools/call`, `resources/list`, `resources/read`.
- Nothing but protocol messages on stdout; logs and engine warnings on stderr.
- A tool surface that mirrors the names, parameters and semantics of Deckset's
  own MCP server where they make sense for deckperfect.
- A server built around injectable transports, testable in memory.

## Non-goals

- HTTP/SSE transport: Deckset only offers local stdio as well.
- The pause screen (`inspect_pause_screen`): deckperfect has no pause screen.
- `windowed` and `rehearsal` presentation modes: the projector mode is
  full screen only (see "What is left out").
- Licences and trials: deckperfect is free.
- Editing the Markdown of a deck: Deckset's tools do not write the source either.
  One deliberate exception came later: `set_document_theme` writes the theme
  directive (see `2026-12-21-visual-theme-selector-design.md`).

## The Deckset behaviour reproduced

Sources: the Deckset documentation topic `ai-skill` ("Connect an AI assistant
on Mac", "What the assistant can do"), the read-only instructions of Deckset's
MCP server, and the input schemas of its tools (loaded, never called).

- Open any presentation by absolute path, or relative to the working directory
  (or to an explicit `workingDirectory`); use the returned `documentID`.
- Inspection: per-slide titles, builds, notes and warnings (`inspect_slides`);
  a semantic tree of one slide with notes, footer, options and build states
  (`inspect_slide_content`); fit/shrink per slide (`inspect_slide_layout`);
  the Markdown of each slide with its line range (`read_slide_source`).
  Revisions are SHA-256 hex digests; `expectedDocumentRevision` rejects a
  changed source.
- `render_markdown` renders one inline Markdown slide without a source file,
  with optional `theme {identifier, variant}`, `aspectRatio {width, height}` and
  `assetBaseDirectory`. `render_slide` renders one saved slide (optional
  zero-based `buildStepIndex`) with an explicit `pixelWidth` into an
  `outputDirectory` whose parent must exist; the directory is created
  atomically and `overwrite: true` replaces it. `export_presentation` renders
  all or one slide, final frames or every build (`builds: final|all`), as PNG
  (a directory) or as a one-slide-per-page vector PDF (a file; `pixelWidth`
  rejected).
- Themes: a shared library; built-ins are immutable; `create_theme` clones a
  theme under a new name; `customize_theme` changes colours, fonts, scales and
  per-category styles; `rename_theme` keeps the identity; `remove_theme` refuses
  built-ins and themes in use by open documents; `apply_theme` applies to one
  document, and "Markdown directives may override".
- Fonts: font IDs are exact PostScript names; `list_fonts` searches family,
  style or ID and filters monospaced faces; `inspect_font` reports
  availability without substitution.
- Presentation control: `start_presentation`, `stop_presentation` (already
  stopped is success), `navigate_presentation` with `next`, `previous` (build
  steps included), `next_slide`, `previous_slide`, `go_to_slide`, `first`,
  `last`, also on a stopped presentation's preview position.
- Documentation: `search_documentation` and `read_documentation`, also exposed
  as resources (`deckset://docs/...` there, `deckperfect://docs/...` here).

## Approach

### Protocol layer

`MCPServer` (library target, `Sources/DeckPerfect/MCP/`) is a pure message
handler: `handle(line:) -> String?` takes one JSON-RPC line and returns the
response line (or `nil` for notifications). `run(transport:)` loops over an
`MCPTransport` (`readLine`/`write`). The stdio transport duplicates the real
stdout to a private descriptor for the protocol and points descriptor 1 at
stderr, so a stray `print` anywhere in the engine can never corrupt the stream.

A small `JSON` value type parses through `JSONSerialization` (telling booleans
from numbers) and serialises by hand with stable key order, so the output is
one line per message and deterministic for tests.

Errors: malformed JSON is `-32700` with `id: null`; a non-object or missing
`jsonrpc`/`method` is `-32600`; an unknown method `-32601`; an unknown tool or
non-object arguments `-32602`. A tool that fails — including arguments that do
not match its schema — returns a normal result with `isError: true` and a text
explaining the problem, so that the model can correct itself (MCP 2025-06-18,
"Error Handling"). Results carry both `structuredContent` and the same JSON as
text, for clients that only read `content`.

Version negotiation: the server answers with the version the client asked for
when it supports it, otherwise with `2025-06-18`.

Everything runs on the main thread, one request at a time: the WebKit engines
(Mermaid, Observable Plot) turn the main run loop by hand and need it.

### Documents

A `DocumentStore` keeps the opened decks in the server process, keyed by a
UUID. Before every tool call that uses a document it compares modification
date and size of the file; when they changed it re-reads and re-parses it.
The revision is the SHA-256 of the file bytes (CryptoKit, a system framework).

Theme resolution for a document, in order: the `theme:` directive of the
Markdown (bundled theme, or a library theme by name or identifier); the theme
applied with `apply_theme`; Plain. This is Deckset's rule ("Markdown
directives may override later"). The variant follows the same source. An
applied library theme that disappears from disk falls back to Plain with a
warning. For `render_markdown` the `theme` argument wins over the directive,
as in Deckset ("optional theme …; otherwise Markdown theme directives … apply").
The CLI without `--mcp` keeps its own rule and never reads the library.

### Inspection

- Warnings per slide: the same messages as the PDF path — overflow, internal
  links with no destination, images not found or unsupported, fonts not
  installed — attributed to a slide by laying slides out one at a time and
  diffing the image and font reports. Document-wide warnings (directives,
  engines) are returned apart.
- Layout: `SlideLayoutResult` per slide — `contentFits` (overflow ≤ 1 pt, the
  PDF threshold), `wasShrunkToFit` (autoscale applied a scale below 1),
  `appliedScale`, `overflow`, and the frames of the content and chrome nodes
  with their kind, in slide points.
- Content: a JSON tree of the parsed slide (groups, columns, blocks with plain
  text and inline structure), presenter notes, footer, the effective options and
  the build steps, with what each step reveals.
- Source: `SlideSourceMap` redoes the parser's split (metadata, separators,
  fences, `slide-dividers`, directive-only chunks that make no slide) on the
  comment-stripped text, which keeps one line per line, and returns the
  Markdown and one-based inclusive line ranges. When its count disagrees with
  the parser's, it says so instead of guessing.

### Rendering and export

PNG goes through `SlideRasterizer` (the projector mode's code), at
`pixelWidth` × the deck aspect ratio, at most 8192 per side, with
`CGImageDestination`. PDF goes through `PDFRenderer`, on a deck rebuilt with
only the selected slides (and, with `builds: all`, one page per build step via
`Slide.atBuildStep`). Output is written to a hidden temporary sibling and moved
into place, so a failed export never leaves a partial set; an existing
destination is an error unless `overwrite` is true.

Names: `render_markdown` → `slide.png`; `render_slide` → `slide-003.png` or
`slide-003-build-2.png`; PNG export → `slide-NNN.png`, or
`slide-NNN-build-K.png` (K 1-based) with `builds: all`.

### Themes

`ThemeLibrary` lists the bundled themes (immutable) and the `.dstheme` JSON
files of a user library at `~/Library/Application Support/deckperfect/Themes`
(override: `DECKPERFECT_THEMES_DIR`). Theme IDs are the `identifier` of the
JSON; variant IDs are the 1-based index as a string, as `-v` takes it (the
variant name is accepted too). Library files are edited as JSON dictionaries,
so unknown keys survive. `create_theme` clones a theme (keeping only the chosen
variant when one is given) under a fresh identifier derived from the name.
`customize_theme` maps Deckset's categories onto the theme format:

| Deckset kind | theme JSON |
|---|---|
| `background` | variant `backgroundColor` |
| `text`, `textStrong`, `textEmphasis` | `paragraph`, `strong`, `emphasis` |
| `header`, `headerStrong`, `headerEmphasis` | `header1`, overrides `header.strong` / `header.emphasis` |
| `footer`, `slideNumber`, `footnote`, `link` | the role of the same name |
| `code` | `code` (+ the five `codeColors`) |
| `quote` | `blockQuote` (+ `quoteAuthor` for the author fields) |
| `list` | `unorderedListBullet`, list indents, `listItem` colour |
| `table` | `table.margin`, `table.separatorHeight`, `tableSeparator` colour |

Fields: `color` (variant role colour), `fontID` (must be an installed
PostScript name), `alignment`, `lineHeight` (→ `lineHeightMultiple`),
`textScale`, `letterCase`. Scales are idempotent: the scale already applied is
stored in the file (`deckperfect-scales`) and a new value multiplies sizes by
`new/old`. Every mutation accepts an optional `expectedRevision`.

### Fonts

`list_fonts` enumerates the faces CoreText can see (`CTFontCollection`),
sorted by PostScript name, with family, style, weight and bold/italic/monospace
traits, filterable and paged. `inspect_font` looks up one exact PostScript
name. `list_font_substitutes` returns the open-font catalogue with the state
`--fonts` prints (installed, fallback, absent).

### Documentation

README.md and AUTHORING.md are embedded in the binary as Swift string
constants generated at build time by a SwiftPM build-tool plugin
(`Plugins/EmbedDocs`, running the `deckperfect-embed-docs` tool target). The
Homebrew formula installs only the executable and `Engines/` into `libexec`, so
a SwiftPM resource bundle would be lost; a generated source file needs nothing
beside the binary and can never be stale, which a committed generated file
could be after every merge. The documents are split into topics at `#`, `##`
and `###` headings (outside code fences); a topic is a heading with its text up
to the next heading of the same or higher level. IDs are `readme/<slug>` and
`authoring/<slug>`, plus `index`. Search scores title and body hits of every
query term and returns a snippet.

### Presentation control

The MCP server spawns `deckperfect <deck> --present --present-control …` as a
child process and talks to it through pipes. The child is the existing
projector mode plus a control channel: it reads commands from stdin
(`<id> next`, `<id> goto 3 0`, `<id> quit`, …), applies them on the main
thread, and writes `<id> position <slide> <step> <count>` lines on stdout after
every change, including the ones made with the keyboard (`- position …`).
When stdin closes the presentation ends, so the window never outlives the
server.

Why a child process rather than AppKit inside the server:

- `PresenterApp.run` owns the main run loop until the talk ends and stops it
  with `NSApp.stop`; the MCP loop also needs the main thread (WebKit engines).
  Two owners of one run loop would mean reworking the projector mode.
- The presenter can press `esc` at any time; in a child that simply exits, the
  server sees it and reports "not running". A crash in the window code cannot
  take the MCP connection down.
- The child receives exactly the options a person would type (theme file,
  variant, aspect ratio, displays), so what is projected is what the CLI shows.

The server keeps a `PresentationModel` per document for the stopped preview:
`navigate_presentation` on a stopped document moves it, and
`start_presentation` starts from there.

## Tools

`get_app_info`, `open_document`, `close_document`, `get_document_state`,
`inspect_slides`, `inspect_slide_content`, `inspect_slide_layout`,
`read_slide_source`, `render_markdown`, `render_slide`, `export_presentation`,
`list_themes`, `inspect_theme`, `apply_theme`, `create_theme`,
`customize_theme`, `rename_theme`, `remove_theme`, `list_fonts`,
`inspect_font`, `list_font_substitutes`, `search_documentation`,
`read_documentation`, `start_presentation`, `stop_presentation`,
`navigate_presentation`.

## Alternatives rejected

- **In-process AppKit with the MCP loop on a background thread**: rendering
  would have to hop to the main thread anyway (WebKit), and the projector's
  run loop ownership would have to change. Rejected for robustness.
- **SwiftPM resources for the documentation**: the Homebrew install copies the
  binary alone into `libexec`; the `.bundle` would be missing.
- **A committed generated `EmbeddedDocs.swift` with a staleness test**: every
  feature branch edits README/AUTHORING, so the generated file would conflict
  or go stale at every merge.
- **Reading README/AUTHORING from disk at run time**: not installed by Homebrew.
- **A third-party MCP SDK**: the project forbids dependencies.

## Decisions taken without the user

1. Flag `--mcp`, accepted alone or with `--engines <dir>`; any other argument
   with it is an error (exit 2), to keep the server's surface explicit.
2. Lenient lifecycle: requests before `initialize` are served, as several
   clients probe with `tools/list` first.
3. Unsupported protocol version requested → answer `2025-06-18`. JSON-RPC
   batches (arrays) are accepted for `2025-03-26` clients.
4. Tool argument errors are tool results with `isError: true`, unknown tools
   are `-32602`.
5. Theme library at `~/Library/Application Support/deckperfect/Themes`,
   `DECKPERFECT_THEMES_DIR` overrides it; library themes do not affect the CLI
   without `--mcp`.
6. Theme precedence in the server: Markdown `theme:` directive, then
   `apply_theme`, then Plain (Deckset's rule, the opposite of `--theme` on the
   CLI). An applied theme lives in the server session, it is not written to the
   Markdown.
7. Variant IDs are the 1-based index as a string; names are accepted too.
8. `documentID` is not required by the theme tools (deckperfect's library does
   not depend on a document); `expectedRevision` is optional.
9. `customize_theme` has no `reset`: the library file does not keep the
   original values. The `letterCase: reset` value removes the override.
10. Only `fullscreen` presentation mode; `windowed` and `rehearsal` return a
    tool error that says so.
11. `render_markdown` refuses Markdown that yields zero or more than one slide;
    aspect ratios other than 16:9 and 4:3 are refused (the engine has two).
12. `render_markdown`/`render_slide` take an optional `includeImage` that adds
    the PNG as an MCP image content block.
13. The presentation child dies when the server's pipe closes.
14. Per-slide warnings are computed on the final build step: build steps never
    change metrics in deckperfect, so the other steps cannot add warnings.
15. Documentation embedded by a build-tool plugin; topics split at `#`–`###`.
16. `customize_theme`'s top-level `textColor` also colours bold and italic text
    (the variant may give them colours of their own that would become
    unreadable on a new background); `textStrong`/`textEmphasis` set them apart.
17. `PDFRenderer.Options.totalSlides` (new, default `nil`): an export of some
    slides or of every build keeps `slide-count` at the deck's count.
18. The end-to-end script runs the built executable rather than
    `swift run deckperfect --mcp`: `swift run` may print build progress, and the
    point of the check is that stdout holds protocol messages only.
19. The formula's `test do` also checks the `initialize` handshake.

## What is left out

- `inspect_pause_screen` (no pause screen in deckperfect).
- Windowed and rehearsal presentations.
- `timeoutSeconds`: the engine has its own timeouts per diagram; nothing else
  can block.
- `customize_theme` reset of whole categories; `graph`, `pikchrGraph` and
  `math` categories.
