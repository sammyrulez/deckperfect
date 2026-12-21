# YAML frontmatter implementation plan

**Spec:** `docs/superpowers/specs/2026-12-18-yaml-frontmatter-design.md`

**Constraints:** no dependency, no network; tests in
`Sources/DeckPerfectTests/YAMLFrontmatterTests.swift` (`runYAMLFrontmatterTests`),
one call line in `main.swift`; decks without frontmatter render exactly as before.

## Tasks

- [x] **1. YAML subset parser** — `Sources/DeckPerfect/Markdown/YAMLSubset.swift`,
  public `YAMLSubset.parse(_:) throws -> YAMLNode`. Tests: block mapping, plain /
  single / double quoted scalars, comments and `#` inside quotes, null, flow and
  block sequences, compact `- key: value` items, nested mappings, literal and folded
  block scalars with chomping, multiline quoted scalars, errors (`a: b: c`, tabs,
  unterminated quotes, bad indentation).
- [x] **2. Frontmatter in `DeckParser`** — detect the leading `---` block in the
  preamble, apply recognised keys, plain commands override. Tests: the docs example,
  Obsidian properties ignored, list under a setting, override order both sides,
  per-slide override, literal footer.
- [x] **3. Backward compatibility** — tests: deck without frontmatter unchanged, a
  leading `---` followed by a heading / prose / list, malformed block kept as content
  with a warning, missing closing `---`.
- [x] **4. Docs** — AUTHORING section on frontmatter.
- [x] **5. Self-review, release build, render an example deck.**
