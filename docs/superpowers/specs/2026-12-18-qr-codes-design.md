# QR codes from a `qr` fence

**Date:** 18 December 2026
**Status:** implemented

## Intent

Deckset's release note: "Create QR codes for links and ASCII text directly in
Markdown, with sharp scaling and scan-friendly colors." A speaker who wants the
audience to open a link should not have to generate an image elsewhere and drop
it next to the deck: the link is written in the Markdown and the code is drawn by
the renderer, locally, as vectors.

## Deckset behaviour reproduced

From the documentation topics `media/09-qr-codes` ("QR Codes") and
`media/08-accessible-media` ("Describe QR codes and chemical structures"):

- **Syntax.** A fenced block whose language is `qr`; the body is the URL or text
  to encode:

  ````markdown
  ```qr, [.description: Open the project website]
  https://example.com/project
  ```
  ````

- `.description` and its alias `.desc` in the opening fence describe the
  destination; quoted descriptions are supported. They do not change the encoded
  content. Missing or blank descriptions mean the generic label "QR Code".
- **Generated locally**, no network, no QR service.
- **Supported content:** ASCII text, up to **2,331 bytes**. Accented characters,
  non-Latin scripts and emoji are not supported. Empty, non-ASCII, oversized or
  otherwise unsupported content produces **a readable error image**, with the
  reason in its alternate text.
- **Colours:** dark squares on a light background, with the clear border QR
  readers need (the quiet zone). The theme's foreground and background colours
  are used when both are fully opaque and have at least **4.5:1** contrast;
  dark-theme colours are swapped as needed; unsuitable colours fall back to
  **black on white**.

2,331 bytes is exactly the byte-mode capacity of a version 40 symbol at error
correction level **M** (ISO/IEC 18004, table 7): Deckset encodes at level M, and
so does deckperfect.

## Goals

1. ```` ```qr ```` fences become a `Block.qr(DiagramBlock)` — the same payload
   type as Mermaid and Plot: definition plus optional description.
2. A QR encoder written from scratch in Swift (`QRCode`): byte mode, level M,
   smallest version 1–40 that fits, Reed–Solomon over GF(256) with the 0x11D
   polynomial, block interleaving, the eight masks with the four ISO penalty
   rules, BCH-coded format (versions ≥ 1) and version information (≥ 7).
3. **Sharp scaling.** The code is drawn as vector rectangles in the PDF: one
   path, made of the horizontal runs of dark modules, filled once (no seams
   between adjacent modules in any viewer). In a bitmap context — the projector
   rasteriser — the module edges are snapped to device pixels, so every module
   is crisp.
4. **Quiet zone** of 4 modules, painted with the light colour, always.
5. **Scan-friendly colours** exactly as the documentation states them.
6. **Invalid content** (empty, non-ASCII, over 2,331 bytes, control characters)
   draws a readable error tile on the slide with the reason, and produces a
   warning with the slide number, so `--strict` fails.
7. Verification: the encoder against known vectors (Reed–Solomon of the
   classic `HELLO WORLD` 1-M codewords, the format-information table) and
   module-by-module against `CIQRCodeGenerator` for a few inputs at the same
   level; a rendered code decoded back with `CIDetector`.

## Non-goals

- **Numeric, alphanumeric and Kanji modes.** Deckset speaks of ASCII text;
  byte mode encodes every ASCII string, and every reader decodes it. Mixed-mode
  optimisation would make some codes one version smaller, nothing more.
- **Accessible PDF / HTML export.** deckperfect has neither, so the description
  is parsed and kept on the block, but not written anywhere yet.
- **Modifiers on the code** (size percentages, `left`/`right`, inline groups):
  the documentation defines none for QR fences.
- **Quoted descriptions containing `]`.** This is a limit of the shared
  `fenceMetadata` reader (Mermaid and Plot have it too); fixing it there is a
  separate change.

## Approach

- `BlockParser`: before the diagram engines, a fence whose language is `qr`
  (case-insensitive) becomes `.qr`. Unlike a Mermaid fence, an empty one is kept:
  Deckset draws an error image for it, and so must we.
- `Sources/DeckPerfect/QRCode/QRCode.swift`: the encoder, a pure value type with
  `QRCode.encode(_:)` throwing `QRCodeError` (`.empty`, `.nonASCII`,
  `.unsupportedCharacter`, `.tooLong(bytes:)`). `QRCode.validate(_:)` is the
  same check without the encoding, used for the warnings.
- `QRSlideNode` (kind `.image`, so it spaces like an image): draws the light tile,
  the quiet zone and the modules; or the error tile with the reason.
- `NodeBuilder`: side = `min(width, content height × 0.5) × scale`, so autoscale
  shrinks it with the rest; aligned like the paragraphs (like a diagram).
  The colours are chosen by `QRColors.resolve(foreground:background:)`.
- `DeckPerfect.engineWarnings` validates every `qr` block and adds
  `slide N: QR code not generated: <reason>`; both the PDF and the `--present`
  paths print those, and `--strict` turns them into exit code 1.

### Alternatives rejected

- **`CIQRCodeGenerator`.** It produces a bitmap with one pixel per module that
  would have to be traced back into rectangles, it chooses the mode on its own,
  and it ties the render to CoreImage. The brief prefers an encoder from scratch;
  CoreImage remains useful as the *oracle* in the tests.
- **A bitmap image node** scaled with nearest-neighbour interpolation. Sharp on
  screen, but not vector in the PDF, and printers resample it.
- **Filling each module as its own rectangle.** Correct, but anti-aliased
  viewers show hairline seams between neighbours; one path of merged runs
  does not.

## Decisions taken without the user

1. **Level M**, inferred from the 2,331-byte limit (v40-M byte capacity).
2. **Byte mode only** (see Non-goals).
3. **The encoded text** is the fence body with its lines joined by `\n` and
   leading/trailing whitespace and blank lines trimmed: an author never means
   the indentation or the trailing newline of the fence.
4. **"Otherwise unsupported content"** = ASCII control characters other than tab
   and newline. Such content is rejected with its own reason.
5. **Size:** a square whose side is the smaller of the column width and half the
   height of the content area (insets excluded), times the autoscale factor. Half
   the height leaves room for a header and the visible link the documentation
   recommends next to the code.
6. **Alignment** follows the paragraph alignment of the theme (and a forced
   layout alignment), like Mermaid diagrams.
7. **Foreground colour** = the paragraph colour (with `[.text:]` applied);
   **background** = the slide background (`[.background-color:]` or the theme).
   With an image background the code still sits on its own light tile.
8. **Swap rule:** of the two colours, the one with the lower relative luminance
   draws the modules and the other fills the tile.
9. **The error image** is a tile (light background, thin outline in the dark
   colour) with "QR code not generated" and the reason, at the largest size that
   fits, sized like a code would be.
10. **Mask choice.** The penalty follows the four rules of §7.8.3. CoreImage
    picks the same mask on 4 of the 5 inputs of the test; on the other it weighs
    the rules differently. Both are valid codes; the test compares module by
    module at CoreImage's mask, and decodes our own choice with `CIDetector`.
11. **The warning** names the slide (1-based) and the reason; it is a render
    warning, not a parse one, so it appears both with `-o` and with `--present`.
