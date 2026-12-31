# Theme from a PowerPoint file — design

## Intent

Someone has a `.pptx` (a company template, a colleague's deck) and wants their
Markdown deck to look like it: the same palette, the same fonts, the same type
scale and margins. deckperfect reads the PowerPoint file and writes a theme in
its own JSON format (`.dptheme`), usable with `--theme-file` and in the MCP theme
library.

## Goals

- Read `.pptx` and `.potx` files (Office Open XML, a ZIP of XML parts).
- Carry over: the colour scheme (`dk1 lt1 dk2 lt2 accent1–6 hlink`), the heading
  and body fonts (`majorFont`, `minorFont`), the title and body sizes, bold,
  alignment and capitals of the slide master, the slide master background colour,
  and the content margins from the title/body placeholders.
- Two entry points: the command line (`--theme-from-pptx`) and an MCP tool
  (`import_pptx_theme`) that saves into the theme library.
- Say what was not carried over: an image or pattern background, fonts that are
  not installed.

## Non-goals

- Converting slides or their content: only the look.
- Background images, logos and decorations of the master: the theme format has
  no place for them (`background-image` is a deck directive).
- Per-layout styling beyond the master (a title layout's bigger title is read
  only for the `only-header` group).
- `.thmx` files, Zip64 archives, encrypted files.

## Approaches considered

1. **Read the XML ourselves, with a small ZIP reader on Apple's `Compression`
   framework** — no dependency, works in the MCP server without spawning
   processes. *Chosen* (my call): the project has no external packages and the
   render never shells out.
2. Unzip with `/usr/bin/unzip` through `Process` — less code, but a temporary
   directory, a child process and a tool that may be missing in a sandbox.
3. Convert through Keynote/AppleScript — heavy, slow, needs Keynote.

## Design

- `ZipArchive` (Sources/DeckPerfect/Import): central directory parsing, stored
  and deflated entries; anything else is an error naming the entry.
- `PowerPointThemeImporter`: follows `presentation.xml` → first slide master →
  its theme through the `.rels` files (with the conventional paths as
  fallback), parses with `XMLDocument` (namespace-agnostic XPath).
- The theme is built on the `plain` theme's JSON, so every contextual group
  (`split`, `only-header`, `4-by-3`, …) exists; fonts, sizes, alignment, letter
  case, insets and variants are replaced. Sizes are scaled from the PowerPoint
  slide width to deckperfect's reference width (1280 pt for 16:9, 1024 for 4:3);
  the header scale and the text roles keep plain's proportions relative to the
  title and body sizes found.
- Variants (my call): **the master's own palette** (background per the master's
  background or `bg1` via the colour map, text `tx1`, titles their master colour,
  links `hlink`, accents for code and header emphasis), then **its dark
  counterpart** (`dk1`/`dk2` background, `lt1` text) or light counterpart when the
  master is dark, then **an accent variant** (`accent1` background, the most
  legible of `lt1`/`dk1` as text).
- The result is loaded with `ThemeLoader` before it is written: never a file the
  renderer refuses.
- CLI: `deckperfect --theme-from-pptx Template.pptx [-o Out.dptheme] [--name N]`,
  printing a summary and the warnings. MCP: `import_pptx_theme { path, name? }`
  → library entry, with the same warnings.

## Left to the builder

The exact mixing ratios of the secondary colours (footer, quote author, table
separator), and the clamping of margins that come out absurd.
