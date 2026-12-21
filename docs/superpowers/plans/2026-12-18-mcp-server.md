# MCP server implementation plan

**Spec:** `docs/superpowers/specs/2026-12-18-mcp-server-design.md`

**Architecture:** a pure JSON-RPC handler (`MCPServer.handle(line:)`) over an
injectable transport; tools grouped by area (documents, inspection, rendering,
themes, fonts, documentation, presentation); the projector mode driven as a
child process with a stdin/stdout control channel.

Tests in `Sources/DeckPerfectTests/MCPServerTests.swift`
(`runMCPServerTests(_:)`), driven through `handle(line:)` with temporary
directories; an end-to-end script `Scripts/mcp-smoke.sh`.

## Tasks

- [x] 1. `JSON` value: parse, serialise one line, stable order. Tests: round
      trip, booleans vs numbers, escaping.
- [x] 2. `MCPServer` protocol: initialize (version negotiation), initialized,
      ping, unknown method, parse error, invalid request, batches,
      `tools/list` with schemas, `tools/call` dispatch, schema validation →
      `isError`. `--mcp` in the CLI with the stdio transport.
- [x] 3. Documentation: build-tool plugin embedding README/AUTHORING; topics,
      search, read; `resources/list` and `resources/read`.
- [x] 4. Documents: open (absolute, relative, workingDirectory), close, state,
      reload on change, revision.
- [x] 5. Inspection: `inspect_slides` (titles, builds, notes, warnings),
      `inspect_slide_content`, `inspect_slide_layout`, `read_slide_source`
      (`SlideSourceMap`).
- [x] 6. Rendering: `render_markdown`, `render_slide`, `export_presentation`
      (PNG/PDF, builds, atomic output, overwrite).
- [x] 7. Themes: library, `list_themes`, `inspect_theme`, `apply_theme`,
      `create_theme`, `customize_theme`, `rename_theme`, `remove_theme`; theme
      resolution of documents through the library.
- [x] 8. Fonts: `list_fonts`, `inspect_font`, `list_font_substitutes`.
- [x] 9. Presentation: `--present-control` channel in the projector mode
      (command parsing tested), `start_presentation`, `stop_presentation`,
      `navigate_presentation` (stopped preview tested).
- [x] 10. `get_app_info`; README "MCP server"; smoke script; self-review;
      release build; PR.
