import Foundation

/// The four signature themes: Zodiak, Folio, Signal and Rally.
///
/// The names come from Deckset's release note ("four new themes … with
/// distinctive typography and color palettes"); the designs are original, since
/// the look of those themes is neither public nor free to copy. Unlike `plain`,
/// `dark` and `ink`, which share one stylesheet and differ only in colours, each
/// of these has a stylesheet of its own, because the typography is the point:
///
/// - **Zodiak** — celestial and editorial. The Zodiak display serif for titles and
///   quotes, DM Sans for the text, small tracked capitals for the third level,
///   centred title and quote slides, ✦ bullets.
/// - **Folio** — a well-set book. Newsreader throughout, sub-heads in small
///   tracked capitals in the accent colour, italic quotes, wide book margins,
///   en-dash bullets.
/// - **Signal** — an instrument panel. Space Grotesk titles, IBM Plex Sans text,
///   IBM Plex Mono for every label (second-level headers, footer, slide number,
///   table headers), content anchored at the top of the slide.
/// - **Rally** — a sports poster. League Gothic in capitals at very large sizes,
///   Barlow for the text, saturated grounds.
///
/// Background photos get a filter of each theme's own: Zodiak blurs them under a
/// veil of the night sky, Folio washes them like a print on paper, Signal
/// pixellates them like a screen, Rally floods them with the team colour.
///
/// Every font is free and declared in `OpenFontCatalog`, with macOS families as
/// fallbacks chosen to keep the character (Didot, Charter, Avenir Next, DIN
/// Condensed) when the free one is not installed.
///
/// Every variant gives every text role a colour at WCAG AA contrast (4.5:1) on its
/// background; the test suite checks it.
extension BuiltInThemes {

    // MARK: - Variants

    /// The colours of one variant. Every role of the theme format is derived
    /// from these few, so the variants of a theme stay consistent.
    struct Palette {
        var name: String
        var background: String
        /// Body text, emphasis, table cells.
        var text: String
        /// First-level headers, strong text, quotes.
        var heading: String
        /// Second-level headers and below (labels, sub-heads).
        var subheading: String
        /// Links and the `header.strong` / `header.emphasis` overrides.
        var accent: String
        /// Quote author, footer, slide number, footnotes.
        var muted: String
        /// Table separators.
        var rule: String
        /// keyword · comment · string · number · plain, as `CodeHighlighter` expects.
        var code: [String]
        /// How strongly the background colour washes over background images
        /// (0…1): the tint the theme filter lays over a photo so that the text
        /// stays legible on it. Light grounds need more than dark ones.
        var wash: Double
    }

    static func variant(_ p: Palette) -> String {
        let code = p.code.map { "\"\($0)\"" }.joined(separator: ", ")
        let alpha = String(format: "%02X", Int((p.wash * 255).rounded()))
        return """
            {
              "name": "\(p.name)", "swatchColor": "\(p.background)",
              "base": {
                "backgroundColor": "\(p.background)",
                "filter": "\(p.background)\(alpha)",
                "paragraph": "\(p.text)",
                "header1": "\(p.heading)",
                "header2": "\(p.subheading)",
                "strong": "\(p.heading)",
                "emphasis": "\(p.text)",
                "blockQuote": "\(p.heading)",
                "quoteAuthor": "\(p.muted)",
                "link": "\(p.accent)",
                "footer": "\(p.muted)",
                "slideNumber": "\(p.muted)",
                "footnote": "\(p.muted)",
                "tableHeader": "\(p.heading)",
                "tableSeparator": "\(p.rule)",
                "codeColors": [\(code)],
                "overrides": { "header.strong": "\(p.accent)", "header.emphasis": "\(p.accent)" }
              }
            }
        """
    }

    static func theme(identifier: String, name: String,
                      stylesheet: String, palettes: [Palette]) -> String {
        """
        {
          "stylesheet": \(stylesheet),
          "variants": [
        \(palettes.map(variant).joined(separator: ",\n"))
          ],
          "identifier": "\(identifier)", "name": "\(name)"
        }
        """
    }

    // MARK: - Zodiak

    static var zodiak: String {
        theme(identifier: "zodiak", name: "Zodiak", stylesheet: """
        {
          "base": {
            "filter": { "identifier": "blur", "configuration": { "blurRadius": 12 } },
            "style": {
              "paragraph": { "font": "DM Sans", "size": 29, "alignment": "left",
                             "lineHeightMultiple": 1.3, "kern": -0.1 },
              "header1": { "font": "Zodiak", "size": 68, "weight": "regular",
                           "lineHeightMultiple": 0.98, "kern": -1.8 },
              "header2": { "font": "Zodiak", "size": 44, "weight": "light",
                           "kern": -0.8, "lineHeightMultiple": 1.05 },
              "header3": { "font": "DM Sans", "size": 20, "weight": "medium",
                           "letterCase": "uppercase", "kern": 2.6, "lineHeightMultiple": 1.2 },
              "header4": { "size": 18 },
              "header5": { "size": 16 },
              "header6": { "size": 15 },
              "strong": { "font": "DM Sans", "weight": "bold" },
              "emphasis": { "font": "DM Sans", "traits": ["italic"] },
              "listItem": { "paragraphSpacing": 12, "alignment": "left" },
              "code": { "font": "IBM Plex Mono", "size": 23, "alignment": "left",
                        "lineHeightMultiple": 1.3 },
              "inlineCodeBlock": { "font": "IBM Plex Mono", "size": 25 },
              "blockQuote": { "font": "Zodiak", "size": 46, "weight": "regular",
                              "traits": ["italic"], "lineHeightMultiple": 1.08, "kern": -0.9 },
              "quoteAuthor": { "font": "DM Sans", "size": 18, "weight": "medium",
                               "letterCase": "uppercase", "kern": 2.4 },
              "footer": { "font": "DM Sans", "size": 13, "letterCase": "uppercase", "kern": 1.8 },
              "slideNumber": { "font": "DM Sans", "size": 13, "kern": 1.2 },
              "footnote": { "font": "DM Sans", "size": 15, "lineHeightMultiple": 1.2 },
              "math": { "alignment": "center" },
              "tableHeader": { "font": "DM Sans", "size": 17, "weight": "medium",
                               "letterCase": "uppercase", "kern": 1.8, "alignment": "left" },
              "tableCell": { "font": "DM Sans", "size": 22, "alignment": "left" },
              "presenterNotes": { "font": "DM Sans", "size": 20 }
            },
            "overrides": {
              "header.strong": { "font": "Zodiak", "weight": "bold" },
              "header.emphasis": { "font": "Zodiak", "traits": ["italic"] }
            },
            "contentInsets": { "top": 64, "left": 88, "bottom": 64, "right": 88 },
            "footerInsets": { "top": 0, "left": 88, "bottom": 36, "right": 88 },
            "table": { "margin": 26, "separatorHeight": 1 },
            "layout": { "identifier": "titillium" },
            "unorderedListBullet": "✦",
            "quoteAuthorPrefix": "",
            "leadingIndentForUnorderedList": 44,
            "leadingIndentForOrderedList": 44,
            "extendedLeadingIndentForOrderedList": 68
          },
          "has-footer": { "contentInsets": { "bottom": 40 } },
          "4-by-3": {
            "contentInsets": { "left": 64, "right": 64 },
            "footerInsets": { "left": 64, "right": 64 }
          },
          "only-header": {
            "layout": { "identifier": "centeredLayout" },
            "style": {
              "header1": { "size": 112, "kern": -3.4, "alignment": "center", "lineHeightMultiple": 0.92 },
              "header2": { "size": 52, "alignment": "center" },
              "header3": { "size": 22, "alignment": "center" }
            }
          },
          "only-quote": {
            "layout": { "identifier": "centeredLayout" },
            "style": {
              "blockQuote": { "size": 72, "kern": -1.6, "alignment": "center", "lineHeightMultiple": 1.02 },
              "quoteAuthor": { "size": 20, "alignment": "center" }
            }
          },
          "split": {
            "style": {
              "paragraph": { "size": 23 },
              "header1": { "size": 52, "kern": -1.3 },
              "header2": { "size": 34 },
              "footnote": { "size": 13 },
              "code": { "size": 18 },
              "listItem": { "paragraphSpacing": 8 },
              "tableCell": { "size": 17 },
              "tableHeader": { "size": 14 }
            },
            "leadingIndentForUnorderedList": 34,
            "leadingIndentForOrderedList": 34,
            "extendedLeadingIndentForOrderedList": 52
          },
          "split.only-header": {
            "style": {
              "header1": { "size": 64, "kern": -1.8 },
              "header2": { "size": 36 },
              "header3": { "size": 18 }
            }
          },
          "split.only-quote": {
            "style": {
              "blockQuote": { "size": 40 },
              "quoteAuthor": { "size": 16 }
            }
          }
        }
        """, palettes: [
            Palette(name: "nocturne", background: "#11132E", text: "#D9D6EA",
                    heading: "#F6EBD3", subheading: "#F6EBD3", accent: "#E8B86B",
                    muted: "#A9A6C9", rule: "#2E3160",
                    code: ["#E8B86B", "#8C89B0", "#9FD3C7", "#F2A7A0", "#D9D6EA"], wash: 0.6),
            Palette(name: "vellum", background: "#F3EDE2", text: "#2E2A36",
                    heading: "#1B1726", subheading: "#1B1726", accent: "#9A3B2C",
                    muted: "#665F70", rule: "#DCD2C2",
                    code: ["#9A3B2C", "#7D7686", "#3E6B4F", "#7A5418", "#2E2A36"], wash: 0.68),
            Palette(name: "eclipse", background: "#0B0B0C", text: "#D8D4CC",
                    heading: "#FFFFFF", subheading: "#FFFFFF", accent: "#FF7A59",
                    muted: "#9E9991", rule: "#2A2928",
                    code: ["#FF7A59", "#7F7A73", "#B5D99C", "#F2C46D", "#D8D4CC"], wash: 0.55),
            Palette(name: "rose", background: "#F6E8E4", text: "#3A2430",
                    heading: "#2A0F1C", subheading: "#2A0F1C", accent: "#A3324F",
                    muted: "#735863", rule: "#E3CCC6",
                    code: ["#A3324F", "#8C7480", "#4D6B3A", "#8A4B12", "#3A2430"], wash: 0.68),
        ])
    }

    // MARK: - Folio

    static var folio: String {
        theme(identifier: "folio", name: "Folio", stylesheet: """
        {
          "base": {
            "filter": { "identifier": "overlay" },
            "style": {
              "paragraph": { "font": "Newsreader", "size": 31, "alignment": "left",
                             "lineHeightMultiple": 1.3 },
              "header1": { "font": "Newsreader", "size": 62, "weight": "medium",
                           "lineHeightMultiple": 1.0, "kern": -1.2 },
              "header2": { "font": "Newsreader", "size": 19, "weight": "semibold",
                           "letterCase": "uppercase", "kern": 3.4, "lineHeightMultiple": 1.2 },
              "header3": { "font": "Newsreader", "size": 34, "weight": "regular",
                           "letterCase": "none", "kern": -0.4, "traits": ["italic"] },
              "header4": { "size": 28 },
              "header5": { "size": 24 },
              "header6": { "size": 21 },
              "strong": { "font": "Newsreader", "weight": "bold" },
              "emphasis": { "font": "Newsreader", "traits": ["italic"] },
              "listItem": { "paragraphSpacing": 10, "alignment": "left" },
              "code": { "font": "IBM Plex Mono", "size": 22, "alignment": "left",
                        "lineHeightMultiple": 1.3 },
              "inlineCodeBlock": { "font": "IBM Plex Mono", "size": 25 },
              "blockQuote": { "font": "Newsreader", "size": 44, "weight": "regular",
                              "traits": ["italic"], "lineHeightMultiple": 1.15, "kern": -0.5 },
              "quoteAuthor": { "font": "Newsreader", "size": 17, "weight": "semibold",
                               "letterCase": "uppercase", "kern": 2.8 },
              "footer": { "font": "Newsreader", "size": 15, "traits": ["italic"] },
              "slideNumber": { "font": "Newsreader", "size": 15 },
              "footnote": { "font": "Newsreader", "size": 16, "lineHeightMultiple": 1.2 },
              "math": { "alignment": "center" },
              "tableHeader": { "font": "Newsreader", "size": 16, "weight": "semibold",
                               "letterCase": "uppercase", "kern": 2.4, "alignment": "left" },
              "tableCell": { "font": "Newsreader", "size": 23, "alignment": "left" },
              "presenterNotes": { "font": "Newsreader", "size": 21 }
            },
            "overrides": {
              "header.strong": { "font": "Newsreader", "weight": "bold" },
              "header.emphasis": { "font": "Newsreader", "traits": ["italic"] }
            },
            "contentInsets": { "top": 72, "left": 120, "bottom": 72, "right": 120 },
            "footerInsets": { "top": 0, "left": 120, "bottom": 36, "right": 120 },
            "table": { "margin": 28, "separatorHeight": 1 },
            "layout": { "identifier": "titillium" },
            "unorderedListBullet": "–",
            "quoteAuthorPrefix": "— ",
            "leadingIndentForUnorderedList": 36,
            "leadingIndentForOrderedList": 40,
            "extendedLeadingIndentForOrderedList": 62
          },
          "has-footer": { "contentInsets": { "bottom": 44 } },
          "4-by-3": {
            "contentInsets": { "left": 80, "right": 80 },
            "footerInsets": { "left": 80, "right": 80 }
          },
          "only-header": {
            "layout": { "identifier": "centeredLayout" },
            "style": {
              "header1": { "size": 92, "kern": -2.2, "alignment": "center", "lineHeightMultiple": 0.98 },
              "header2": { "size": 21, "alignment": "center" },
              "header3": { "size": 40, "alignment": "center" }
            }
          },
          "only-quote": {
            "layout": { "identifier": "centeredLayout" },
            "style": {
              "blockQuote": { "size": 62, "kern": -1.0, "alignment": "center", "lineHeightMultiple": 1.1 },
              "quoteAuthor": { "size": 18, "alignment": "center" }
            }
          },
          "split": {
            "style": {
              "paragraph": { "size": 24 },
              "header1": { "size": 48, "kern": -0.9 },
              "header2": { "size": 16 },
              "header3": { "size": 28 },
              "footnote": { "size": 13 },
              "code": { "size": 18 },
              "listItem": { "paragraphSpacing": 8 },
              "tableCell": { "size": 18 },
              "tableHeader": { "size": 13 }
            },
            "contentInsets": { "left": 72, "right": 72 },
            "leadingIndentForUnorderedList": 30,
            "leadingIndentForOrderedList": 32,
            "extendedLeadingIndentForOrderedList": 50
          },
          "split.only-header": {
            "style": {
              "header1": { "size": 56, "kern": -1.2 },
              "header2": { "size": 17 },
              "header3": { "size": 30 }
            }
          },
          "split.only-quote": {
            "style": {
              "blockQuote": { "size": 38 },
              "quoteAuthor": { "size": 15 }
            }
          }
        }
        """, palettes: [
            Palette(name: "ivory", background: "#F7F2E8", text: "#2B2622",
                    heading: "#17130F", subheading: "#8E2C24", accent: "#8E2C24",
                    muted: "#6B6157", rule: "#DDD3C3",
                    code: ["#8E2C24", "#867B70", "#3F6B3A", "#7A5A12", "#2B2622"], wash: 0.72),
            Palette(name: "sage", background: "#E9EDE4", text: "#26302A",
                    heading: "#141C17", subheading: "#3D6A4C", accent: "#3D6A4C",
                    muted: "#59665D", rule: "#CBD3C6",
                    code: ["#3D6A4C", "#76827A", "#7A4E1E", "#6B3F6B", "#26302A"], wash: 0.72),
            Palette(name: "library", background: "#231E1A", text: "#E6DCCB",
                    heading: "#F7EFE2", subheading: "#D9A55B", accent: "#D9A55B",
                    muted: "#AFA190", rule: "#40372F",
                    code: ["#D9A55B", "#8E8273", "#A9C48E", "#E39C86", "#E6DCCB"], wash: 0.62),
            Palette(name: "harbour", background: "#EDF1F5", text: "#1F2937",
                    heading: "#0E1726", subheading: "#2C5A8C", accent: "#2C5A8C",
                    muted: "#566275", rule: "#CDD6E0",
                    code: ["#2C5A8C", "#7A8596", "#3E6B4F", "#8A4B12", "#1F2937"], wash: 0.72),
        ])
    }

    // MARK: - Signal

    static var signal: String {
        theme(identifier: "signal", name: "Signal", stylesheet: """
        {
          "base": {
            "filter": { "identifier": "pixel",
                        "configuration": { "pixelScale": 14, "minimumOpacity": 0.78, "maximumOpacity": 0.78 } },
            "style": {
              "paragraph": { "font": "IBM Plex Sans", "size": 28, "alignment": "left",
                             "lineHeightMultiple": 1.32 },
              "header1": { "font": "Space Grotesk", "size": 62, "weight": "bold",
                           "lineHeightMultiple": 0.98, "kern": -1.8 },
              "header2": { "font": "IBM Plex Mono", "size": 21, "weight": "medium",
                           "letterCase": "uppercase", "kern": 2.2, "lineHeightMultiple": 1.25 },
              "header3": { "size": 19 },
              "header4": { "size": 18 },
              "header5": { "size": 17 },
              "header6": { "size": 16 },
              "strong": { "font": "IBM Plex Sans", "weight": "bold" },
              "emphasis": { "font": "IBM Plex Sans", "traits": ["italic"] },
              "listItem": { "paragraphSpacing": 10, "alignment": "left" },
              "code": { "font": "IBM Plex Mono", "size": 23, "alignment": "left",
                        "lineHeightMultiple": 1.3 },
              "inlineCodeBlock": { "font": "IBM Plex Mono", "size": 25 },
              "blockQuote": { "font": "Space Grotesk", "size": 44, "weight": "medium",
                              "lineHeightMultiple": 1.08, "kern": -1.1 },
              "quoteAuthor": { "font": "IBM Plex Mono", "size": 17, "letterCase": "uppercase",
                               "kern": 1.8 },
              "footer": { "font": "IBM Plex Mono", "size": 13, "letterCase": "uppercase", "kern": 1.2 },
              "slideNumber": { "font": "IBM Plex Mono", "size": 13 },
              "footnote": { "font": "IBM Plex Sans", "size": 15, "lineHeightMultiple": 1.2 },
              "math": { "alignment": "center" },
              "tableHeader": { "font": "IBM Plex Mono", "size": 16, "weight": "medium",
                               "letterCase": "uppercase", "kern": 1.4, "alignment": "left" },
              "tableCell": { "font": "IBM Plex Sans", "size": 21, "alignment": "left" },
              "presenterNotes": { "font": "IBM Plex Sans", "size": 20 }
            },
            "overrides": {
              "header.strong": { "font": "Space Grotesk", "weight": "bold" },
              "header.emphasis": { "font": "Space Grotesk", "weight": "bold" }
            },
            "contentInsets": { "top": 76, "left": 80, "bottom": 60, "right": 80 },
            "footerInsets": { "top": 0, "left": 80, "bottom": 34, "right": 80 },
            "table": { "margin": 24, "separatorHeight": 1 },
            "layout": { "identifier": "leftAlignedLayout" },
            "unorderedListBullet": "→",
            "quoteAuthorPrefix": "// ",
            "leadingIndentForUnorderedList": 42,
            "leadingIndentForOrderedList": 42,
            "extendedLeadingIndentForOrderedList": 64
          },
          "has-footer": { "contentInsets": { "bottom": 36 } },
          "4-by-3": {
            "contentInsets": { "left": 60, "right": 60 },
            "footerInsets": { "left": 60, "right": 60 }
          },
          "only-header": {
            "layout": { "identifier": "titillium" },
            "style": {
              "header1": { "size": 116, "kern": -4.2, "lineHeightMultiple": 0.9 },
              "header2": { "size": 30 },
              "header3": { "size": 24 }
            }
          },
          "only-quote": {
            "layout": { "identifier": "titillium" },
            "style": {
              "blockQuote": { "size": 66, "kern": -1.8, "lineHeightMultiple": 1.0 },
              "quoteAuthor": { "size": 18 }
            }
          },
          "split": {
            "style": {
              "paragraph": { "size": 22 },
              "header1": { "size": 48, "kern": -1.3 },
              "header2": { "size": 17 },
              "footnote": { "size": 13 },
              "code": { "size": 18 },
              "listItem": { "paragraphSpacing": 8 },
              "tableCell": { "size": 17 },
              "tableHeader": { "size": 13 }
            },
            "leadingIndentForUnorderedList": 32,
            "leadingIndentForOrderedList": 32,
            "extendedLeadingIndentForOrderedList": 50
          },
          "split.only-header": {
            "style": {
              "header1": { "size": 64, "kern": -2.0 },
              "header2": { "size": 18 },
              "header3": { "size": 17 }
            }
          },
          "split.only-quote": {
            "style": {
              "blockQuote": { "size": 38 },
              "quoteAuthor": { "size": 15 }
            }
          }
        }
        """, palettes: [
            Palette(name: "terminal", background: "#0B0F0E", text: "#D5DED9",
                    heading: "#FFFFFF", subheading: "#3DDC84", accent: "#3DDC84",
                    muted: "#8E9E96", rule: "#25302C",
                    code: ["#3DDC84", "#6F7F78", "#F2C46D", "#7CC7FF", "#D5DED9"], wash: 0.78),
            Palette(name: "beacon", background: "#FFFFFF", text: "#1A1A1A",
                    heading: "#000000", subheading: "#D11F17", accent: "#D11F17",
                    muted: "#5C5C5C", rule: "#DADADA",
                    code: ["#D11F17", "#808080", "#1F7A3A", "#1D5FBF", "#1A1A1A"], wash: 0.78),
            Palette(name: "hazard", background: "#FFD60A", text: "#141414",
                    heading: "#000000", subheading: "#000000", accent: "#8C1A00",
                    muted: "#4D4300", rule: "#C9A800",
                    code: ["#8C1A00", "#6E5E00", "#1F4D2B", "#2B3A8C", "#141414"], wash: 0.78),
            Palette(name: "radar", background: "#06192E", text: "#CFE3F2",
                    heading: "#FFFFFF", subheading: "#4FD1E8", accent: "#4FD1E8",
                    muted: "#89A6BE", rule: "#1A3655",
                    code: ["#4FD1E8", "#6E8AA3", "#F2C46D", "#F59AB8", "#CFE3F2"], wash: 0.78),
        ])
    }

    // MARK: - Rally

    static var rally: String {
        theme(identifier: "rally", name: "Rally", stylesheet: """
        {
          "base": {
            "filter": { "identifier": "overlay" },
            "style": {
              "paragraph": { "font": "Barlow", "size": 30, "alignment": "left",
                             "lineHeightMultiple": 1.25 },
              "header1": { "font": "League Gothic", "size": 100, "weight": "regular",
                           "letterCase": "uppercase", "lineHeightMultiple": 0.88, "kern": 0.6 },
              "header2": { "size": 58, "kern": 0.8, "lineHeightMultiple": 0.95 },
              "header3": { "font": "Barlow", "size": 24, "weight": "bold",
                           "kern": 2.0, "lineHeightMultiple": 1.15 },
              "header4": { "size": 21 },
              "header5": { "size": 19 },
              "header6": { "size": 17 },
              "strong": { "font": "Barlow", "weight": "bold" },
              "emphasis": { "font": "Barlow", "traits": ["italic"] },
              "listItem": { "paragraphSpacing": 12, "alignment": "left" },
              "code": { "font": "Space Mono", "size": 22, "alignment": "left",
                        "lineHeightMultiple": 1.3 },
              "inlineCodeBlock": { "font": "Space Mono", "size": 25 },
              "blockQuote": { "font": "League Gothic", "size": 76, "weight": "regular",
                              "letterCase": "uppercase", "lineHeightMultiple": 0.95, "kern": 0.6 },
              "quoteAuthor": { "font": "Barlow", "size": 20, "weight": "bold",
                               "letterCase": "uppercase", "kern": 2.0 },
              "footer": { "font": "Barlow", "size": 14, "weight": "bold",
                          "letterCase": "uppercase", "kern": 1.8 },
              "slideNumber": { "font": "Barlow", "size": 14, "weight": "bold" },
              "footnote": { "font": "Barlow", "size": 15, "lineHeightMultiple": 1.2 },
              "math": { "alignment": "center" },
              "tableHeader": { "font": "Barlow", "size": 19, "weight": "bold",
                               "letterCase": "uppercase", "kern": 1.6, "alignment": "left" },
              "tableCell": { "font": "Barlow", "size": 22, "alignment": "left" },
              "presenterNotes": { "font": "Barlow", "size": 20 }
            },
            "overrides": {
              "header.strong": { "font": "League Gothic", "weight": "regular" },
              "header.emphasis": { "font": "League Gothic", "weight": "regular" }
            },
            "contentInsets": { "top": 60, "left": 76, "bottom": 60, "right": 76 },
            "footerInsets": { "top": 0, "left": 76, "bottom": 34, "right": 76 },
            "table": { "margin": 24, "separatorHeight": 2 },
            "layout": { "identifier": "titillium" },
            "unorderedListBullet": "▸",
            "quoteAuthorPrefix": "",
            "leadingIndentForUnorderedList": 40,
            "leadingIndentForOrderedList": 44,
            "extendedLeadingIndentForOrderedList": 66
          },
          "has-footer": { "contentInsets": { "bottom": 36 } },
          "4-by-3": {
            "contentInsets": { "left": 56, "right": 56 },
            "footerInsets": { "left": 56, "right": 56 }
          },
          "only-header": {
            "style": {
              "header1": { "size": 196, "lineHeightMultiple": 0.84, "kern": 1.0 },
              "header2": { "size": 76 },
              "header3": { "size": 28 }
            }
          },
          "only-quote": {
            "style": {
              "blockQuote": { "size": 116, "lineHeightMultiple": 0.9 },
              "quoteAuthor": { "size": 22 }
            }
          },
          "split": {
            "style": {
              "paragraph": { "size": 23 },
              "header1": { "size": 72 },
              "header2": { "size": 44 },
              "header3": { "size": 19 },
              "footnote": { "size": 13 },
              "code": { "size": 18 },
              "listItem": { "paragraphSpacing": 8 },
              "tableCell": { "size": 17 },
              "tableHeader": { "size": 15 }
            },
            "leadingIndentForUnorderedList": 32,
            "leadingIndentForOrderedList": 34,
            "extendedLeadingIndentForOrderedList": 52
          },
          "split.only-header": {
            "style": {
              "header1": { "size": 112 },
              "header2": { "size": 52 },
              "header3": { "size": 22 }
            }
          },
          "split.only-quote": {
            "style": {
              "blockQuote": { "size": 64 },
              "quoteAuthor": { "size": 17 }
            }
          }
        }
        """, palettes: [
            Palette(name: "varsity", background: "#1B2A80", text: "#E8ECFF",
                    heading: "#FFFFFF", subheading: "#FFC629", accent: "#FFC629",
                    muted: "#B4BEF0", rule: "#3A4AA6",
                    code: ["#FFC629", "#9AA6E6", "#9BE3B0", "#FF9F8A", "#E8ECFF"], wash: 0.66),
            Palette(name: "flare", background: "#B3301A", text: "#FFF4EE",
                    heading: "#FFFFFF", subheading: "#FFE066", accent: "#FFE066",
                    muted: "#FFD3C4", rule: "#D2563F",
                    code: ["#FFE066", "#F3B4A3", "#FFFFFF", "#FFE8C2", "#FFF4EE"], wash: 0.66),
            Palette(name: "pitch", background: "#0D4A2D", text: "#E3F4E9",
                    heading: "#FFFFFF", subheading: "#C8F03C", accent: "#C8F03C",
                    muted: "#A5CDB5", rule: "#2A6A49",
                    code: ["#C8F03C", "#8DB89F", "#FFE08A", "#9FD8FF", "#E3F4E9"], wash: 0.66),
            Palette(name: "chalk", background: "#F2EFE6", text: "#1E1E1E",
                    heading: "#111111", subheading: "#C2321B", accent: "#C2321B",
                    muted: "#5C5850", rule: "#D8D3C6",
                    code: ["#C2321B", "#7E796F", "#1F6B3A", "#1D4FA8", "#1E1E1E"], wash: 0.74),
        ])
    }
}
