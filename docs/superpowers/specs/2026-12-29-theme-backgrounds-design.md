# Theme backgrounds: gradients and pictures — design

Follow-up to `2026-12-29-pptx-theme-import-design.md`, whose non-goals listed
picture and gradient backgrounds. The user asked for both (logos stay out).

## Decided by the user
- Gradients and background pictures, built together.
- A picture is referenced by a path **relative to where the theme is saved**.

## Design (my calls)
- Two optional keys in a variant's `base`, beside `backgroundColor`:
  `backgroundGradient { colors, locations?, angle }` (degrees clockwise from
  left → right, PowerPoint's convention) and `backgroundImage` (relative to the
  theme file's folder; absolute and `~` paths accepted). Per variant, so a
  `dark` variant does not inherit the light master's picture.
- `ThemeLoader.load(_:baseURL:)` resolves the path; `load(contentsOf:)` and the
  MCP library pass the theme's folder.
- Drawing order: colour → gradient → picture. The theme picture is never
  filtered (it is the template's own) and is replaced by a slide's own picture or
  `background-color`. `backgroundColor` stays the colour legibility and filters
  are judged against: the importer sets it to the gradient's average or the
  picture's average colour.
- Importer: `gradFill` (linear angle; radial drawn as linear with a warning),
  `blipFill` from the master or from the theme's background fill styles via
  `bgRef`, with `duotone` and `alphaModFix` baked into an opaque PNG; `hueMod`
  and `satMod` join the colour transforms, applied in order. The picture goes in
  `<theme name>/background.<ext>` beside the theme (CLI) or `<identifier>/` in the
  library (MCP). EMF/WMF pictures are reported, not converted.
