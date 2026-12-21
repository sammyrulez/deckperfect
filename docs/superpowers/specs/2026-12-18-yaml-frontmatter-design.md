# YAML frontmatter for presentation settings

**Date:** 18 December 2026
**Status:** implemented

## Intent

Deckset's release note: "Use YAML frontmatter for presentation settings, alongside
Obsidian properties." A deck written in Obsidian, or in any editor that keeps note
properties in a leading `---` block, must render with its settings read from that
block, and its other properties (`tags`, `aliases`, …) must not leak into the first
slide. Today such a block is read as the first slide's text: the `---` lines are
slide separators, so the properties become a slide of `key: value` lines.

## Deckset behaviour reproduced

Source: Deckset documentation, topic `customization/01-configuration-commands`,
section "YAML frontmatter".

1. A YAML block delimited by `---` at the start of the document holds presentation
   settings, with the same command names as the plain commands (`title`,
   `theme: Zodiak, 1`, `autoscale: true`, `footer: '**Draft**'`,
   `pause-screen: |` …).
2. Only recognised top-level settings are read. Other note properties — Obsidian
   `tags`, `aliases`, nested custom properties — stay out of the slides. A list or a
   mapping under a setting name is not interpreted as a scalar command value.
3. YAML quoting rules apply: single and double quotes, an unquoted `#` starts a
   comment, literal blocks (`|`) with indented lines for multiline `footer` and
   `pause-screen`. The Deckset `<<<` / `>>>` multiline form belongs outside YAML.
4. Ordinary Deckset commands before or after the frontmatter, still before the first
   slide's content, override the corresponding YAML settings. Per-slide commands
   override as usual. Later `---` lines divide slides.
5. If the leading block is malformed YAML or is not a mapping, it is left as slide
   content rather than silently discarded.

## Goals

- Recognise the frontmatter in the preamble of `DeckParser`, on top of the existing
  `key: value` reading, which keeps working unchanged.
- A small YAML subset parser written from scratch (`YAMLSubset.swift`), no
  dependency: block mappings, block sequences (`- a`, including compact
  `- key: value` items), nested mappings, flow sequences and mappings
  (`[a, b]`, `{a: 1}`), plain / single-quoted (`''` escape) / double-quoted (the
  usual backslash escapes) scalars, comments, literal `|` and folded `>` block
  scalars with chomping (`-`, `+`) and indentation indicators.
- Every recognised setting goes through the very same `apply` as the plain command,
  so supported, accepted-without-effect and slide-level settings behave exactly
  like their plain spelling.
- Plain commands beat YAML ones regardless of whether they come before or after the
  block.

## Non-goals

- Full YAML 1.2: anchors and aliases (`&a` is skipped, `*a` is an error), tags
  beyond skipping them (`!!str`), complex keys (`? `), multi-document streams,
  directives (`%YAML`). Obsidian never writes them.
- The `<<<` / `>>>` multiline command form, which this engine does not read in the
  plain preamble either; inside YAML it is just the string `<<<`.
- Implementing settings the engine does not support yet (`pause-screen`,
  `time-budget`, `logo`, …). They behave as their plain spelling does today.

## Approach

`DeckParser` section "1. Leading metadata" gains one case: when the preamble loop
reaches a line that is exactly `---` (trailing spaces allowed) and no frontmatter has
been read yet, it looks for the next line that is exactly `---`. The lines between
are handed to `YAMLSubset.parse`. If the result is a mapping, the block is
frontmatter: its recognised top-level keys become `CommandParser.Command`s held
aside, the cursor jumps past the closing `---`, and the preamble loop carries on (so
plain commands may follow, with blank lines in between as before). Otherwise the
loop stops at the opening `---` exactly as it does today, and the block is split
into slides as before.

At the end of the preamble the YAML commands are applied first, then the plain
ones in source order: the plain spelling wins whatever its position.

Value conversion: a scalar becomes the command value as a string, trimmed like a
plain command value. A YAML null (empty value, `~`, `null`) becomes the empty value,
which is what `slidenumbers:` with nothing after the colon means today (true for
booleans). YAML booleans need no translation: `true`/`false`/`yes`/`no`/`on`/`off`
reach `CommandParser.boolean` as written, which already reads them that way, and a
`footer: Yes` keeps its text.

### Alternatives rejected

- **Converting the YAML block into plain `key: value` lines** and feeding them to the
  existing loop. Breaks as soon as a value is multiline, quoted or contains `#`, and
  loses the "plain beats YAML" order.
- **A general YAML library.** Forbidden (no dependencies) and far more than needed.
- **Treating any leading `---` block as frontmatter.** Would swallow the first slide
  of decks that open with a separator.

## Backward compatibility: a leading `---`

Today a document starting with `---` simply starts with a separator: the empty
"slide" before it is dropped. That remains true whenever the block up to the next
`---` is not a YAML mapping — which covers ordinary slides: a header (`# Title` is a
YAML comment, so the block is empty), a paragraph (a scalar), a list (a sequence),
an image, prose with a colon in the middle (malformed). Only a block whose every
line is a `key: value` mapping, or a nested property under one, is taken as
frontmatter, as Deckset does.

## Decisions taken without the user

1. **Frontmatter only at the head of the preamble.** It must open on the first line,
   or after plain commands (and the blank lines the preamble already allows). A
   blank line before it at the very top ends the preamble as today. Only one block
   is read; a second `---` is a separator.
2. **Delimiters are exactly `---`.** Spaced variants (`- - -`) or longer dashes are
   separators only; the YAML end marker `...` is not accepted as closing. If no
   closing `---` exists, there is no frontmatter.
3. **Unknown keys are silently ignored** in YAML, while the plain preamble warns
   about them. In YAML the namespace is shared with note properties, and the
   documentation says they "stay out of the slides" — a warning per Obsidian
   property would be noise. Keys known to the engine (including the
   accepted-without-effect ones like `pause-screen`) behave as the plain command.
4. **Keys are matched case-insensitively**, like the plain commands (which are
   lowercased).
5. **A list or mapping under a recognised setting is ignored with a warning**
   (`frontmatter setting «theme» is a list — ignored`): it is likely an author's
   mistake, unlike an unknown property.
6. **Malformed frontmatter warns only when it looks like frontmatter**: the parse
   fails and the first significant line has the shape `key:`. Then the block stays
   as slide content (Deckset's rule) and a warning names the line and the reason.
   A non-mapping block (a heading, prose, a list) gives no warning: it is just a
   first slide after a separator.
7. **Values are trimmed** of surrounding whitespace and newlines, like plain command
   values; so the clip chomping of `|` does not add an empty line to a footer.
8. **Duplicate keys**: the last one wins, as with repeated plain commands, instead
   of failing the block.
9. **Multiline quoted scalars and multiline flow collections** are supported with
   YAML folding (a single line break becomes a space, an empty line a newline).
10. **HTML comments** are stripped from the whole source before any parsing, as
    before; a `<!-- -->` inside a YAML block disappears too.
11. **A multiline footer** (literal block) reaches the footer as text with line
    breaks; the footer renders it with the inline parser, as any footer.
