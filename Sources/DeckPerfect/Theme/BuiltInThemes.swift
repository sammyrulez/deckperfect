import Foundation

/// The bundled themes, written in the same JSON schema as the external ones so
/// that they go through exactly the same loader and the same cascade.
///
/// `plain`, `dark` and `ink` only use fonts that ship with macOS; the four
/// signature themes (`BuiltInThemes+Signature.swift`) ask for free fonts listed in
/// `OpenFontCatalog`, with macOS fallbacks.
public enum BuiltInThemes {

    public static let names = ["plain", "dark", "ink", "zodiak", "folio", "signal", "rally"]

    /// The bundled name a user-typed one stands for: case and spaces do not
    /// count (`Zodiak`, ` ZODIAK `). `nil` when no bundled theme has that name.
    public static func canonicalName(_ name: String) -> String? {
        let key = name.lowercased().replacingOccurrences(of: " ", with: "")
        return names.contains(key) ? key : nil
    }

    /// The bundled theme with that name. An unknown name falls back to `plain`:
    /// a deck written for another app may name a theme that is not bundled here.
    public static func theme(named name: String?) throws -> ThemeDocument {
        try ThemeLoader().load(source(named: canonicalName(name ?? "plain") ?? "plain") ?? plain)
    }

    /// The JSON of a bundled theme, by canonical name; `nil` for an unknown one.
    public static func source(named name: String) -> String? {
        switch name {
        case "plain": return plain
        case "dark": return dark
        case "ink": return ink
        case "zodiak": return zodiak
        case "folio": return folio
        case "signal": return signal
        case "rally": return rally
        default: return nil
        }
    }

    // MARK: - Shared base

    /// The body of the stylesheet is identical across the bundled themes: only
    /// the fonts and the colour variants change. Interpolated into each theme.
    private static func stylesheet(text: String, accent: String, code: String) -> String {
        """
          "stylesheet": {
            "base": {
              "filter": { "identifier": "titillium" },
              "style": {
                "paragraph": { "font": "\(text)", "size": 30, "alignment": "left",
                               "lineHeightMultiple": 1.25, "kern": -0.2 },
                "header1": { "font": "\(accent)", "size": 58, "weight": "bold",
                             "lineHeightMultiple": 0.95, "kern": -1.6 },
                "header2": { "size": 44, "kern": -1.2 },
                "header3": { "size": 34, "kern": -0.9 },
                "header4": { "size": 27, "kern": -0.6 },
                "header5": { "size": 23, "kern": -0.4 },
                "header6": { "size": 20, "kern": -0.2 },
                "strong": { "font": "\(text)", "weight": "bold" },
                "emphasis": { "font": "\(text)", "traits": ["italic"] },
                "listItem": { "paragraphSpacing": 11, "alignment": "left" },
                "code": { "font": "\(code)", "size": 24, "alignment": "left",
                          "lineHeightMultiple": 1.3 },
                "inlineCodeBlock": { "font": "\(code)", "size": 27 },
                "blockQuote": { "font": "\(accent)", "size": 42, "weight": "bold",
                                "lineHeightMultiple": 1.05, "kern": -1.2 },
                "quoteAuthor": { "font": "\(text)", "size": 24,
                                 "lineHeightMultiple": 1.3, "kern": -0.2 },
                "footer": { "font": "\(text)", "size": 14 },
                "slideNumber": { "font": "\(text)", "size": 14 },
                "footnote": { "font": "\(text)", "size": 15, "lineHeightMultiple": 1.2 },
                "math": { "alignment": "center" },
                "tableHeader": { "font": "\(text)", "size": 22, "weight": "bold", "alignment": "left" },
                "tableCell": { "font": "\(text)", "size": 22, "alignment": "left" },
                "presenterNotes": { "font": "\(text)", "size": 20 }
              },
              "overrides": {
                "header.strong": { "font": "\(accent)", "weight": "bold" },
                "header.emphasis": { "font": "\(accent)", "traits": ["italic"] }
              },
              "contentInsets": { "top": 60, "left": 70, "bottom": 60, "right": 70 },
              "footerInsets": { "top": 0, "left": 70, "bottom": 34, "right": 70 },
              "table": { "margin": 26, "separatorHeight": 1 },
              "layout": { "identifier": "titillium" },
              "unorderedListBullet": "•",
              "quoteAuthorPrefix": "— ",
              "leadingIndentForUnorderedList": 42,
              "leadingIndentForOrderedList": 42,
              "extendedLeadingIndentForOrderedList": 66
            },
            "has-footer": { "contentInsets": { "bottom": 34 } },
            "4-by-3": {
              "contentInsets": { "left": 56, "right": 56 },
              "footerInsets": { "left": 56, "right": 56 }
            },
            "only-header": {
              "style": {
                "header1": { "size": 86 },
                "header2": { "size": 56 },
                "header3": { "size": 40 }
              }
            },
            "only-quote": { "style": { "blockQuote": { "size": 68 } } },
            "split": {
              "style": {
                "paragraph": { "size": 23 },
                "footnote": { "size": 13 },
                "code": { "size": 18 },
                "listItem": { "paragraphSpacing": 8 },
                "tableCell": { "size": 17 },
                "tableHeader": { "size": 17 }
              },
              "leadingIndentForUnorderedList": 32,
              "leadingIndentForOrderedList": 32,
              "extendedLeadingIndentForOrderedList": 50
            },
            "split.only-header": {
              "style": {
                "header1": { "size": 44, "kern": -1.2 },
                "header2": { "size": 34, "kern": -0.9 },
                "header3": { "size": 27, "kern": -0.6 }
              }
            },
            "split.only-quote": {
              "style": {
                "blockQuote": { "size": 36 },
                "quoteAuthor": { "size": 19 }
              }
            }
          }
        """
    }

    // MARK: - Themes

    static var plain: String {
        """
        {
        \(stylesheet(text: "Helvetica Neue", accent: "Helvetica Neue", code: "Menlo")),
          "variants": [
            {
              "name": "light", "swatchColor": "#FFFFFF",
              "base": {
                "backgroundColor": "#FFFFFF",
                "paragraph": "#22262B",
                "header1": "#0B0D10",
                "strong": "#0B0D10",
                "emphasis": "#22262B",
                "blockQuote": "#0B0D10",
                "quoteAuthor": "#5A6472",
                "link": "#0B63CE",
                "footer": "#8A94A3",
                "slideNumber": "#8A94A3",
                "footnote": "#5A6472",
                "tableSeparator": "#D4D9E0",
                "codeColors": ["#A626A4", "#8A94A3", "#4F8A2E", "#C18401", "#22262B"],
                "overrides": { "header.strong": "#0B63CE", "header.emphasis": "#5A6472" }
              }
            },
            {
              "name": "warm", "swatchColor": "#FBF5EC",
              "base": {
                "backgroundColor": "#FBF5EC",
                "paragraph": "#3A322A",
                "header1": "#1C1711",
                "strong": "#1C1711",
                "blockQuote": "#1C1711",
                "quoteAuthor": "#7A6C5C",
                "link": "#A8541B",
                "footer": "#A2927E",
                "slideNumber": "#A2927E",
                "footnote": "#7A6C5C",
                "tableSeparator": "#E2D6C3",
                "codeColors": ["#A8541B", "#A2927E", "#4F7A2E", "#8A6D1F", "#3A322A"],
                "overrides": { "header.strong": "#A8541B", "header.emphasis": "#7A6C5C" }
              }
            }
          ],
          "identifier": "plain", "name": "Plain"
        }
        """
    }

    static var dark: String {
        """
        {
        \(stylesheet(text: "Helvetica Neue", accent: "Helvetica Neue", code: "Menlo")),
          "variants": [
            {
              "name": "midnight", "swatchColor": "#14171C",
              "base": {
                "backgroundColor": "#14171C",
                "paragraph": "#D3D9E2",
                "header1": "#FFFFFF",
                "strong": "#FFFFFF",
                "emphasis": "#A9B4C4",
                "blockQuote": "#FFFFFF",
                "quoteAuthor": "#8993A3",
                "link": "#5AA9FF",
                "footer": "#6B7686",
                "slideNumber": "#6B7686",
                "footnote": "#8993A3",
                "tableSeparator": "#2C3340",
                "codeColors": ["#C792EA", "#6B7686", "#A5D66F", "#F0C674", "#D3D9E2"],
                "overrides": { "header.strong": "#5AA9FF", "header.emphasis": "#A9B4C4" }
              }
            },
            {
              "name": "forest", "swatchColor": "#10231C",
              "base": {
                "backgroundColor": "#10231C",
                "paragraph": "#CFE4D9",
                "header1": "#FFFFFF",
                "strong": "#FFFFFF",
                "blockQuote": "#FFFFFF",
                "quoteAuthor": "#84A496",
                "link": "#6FE0A8",
                "footer": "#5F7C70",
                "slideNumber": "#5F7C70",
                "footnote": "#84A496",
                "tableSeparator": "#24453A",
                "codeColors": ["#6FE0A8", "#5F7C70", "#E6D27A", "#8FD0F0", "#CFE4D9"],
                "overrides": { "header.strong": "#6FE0A8", "header.emphasis": "#84A496" }
              }
            }
          ],
          "identifier": "dark", "name": "Dark"
        }
        """
    }

    static var ink: String {
        """
        {
        \(stylesheet(text: "Georgia", accent: "Georgia", code: "Menlo")),
          "variants": [
            {
              "name": "paper", "swatchColor": "#F4F1EA",
              "base": {
                "backgroundColor": "#F4F1EA",
                "paragraph": "#2B2B2B",
                "header1": "#111111",
                "strong": "#111111",
                "blockQuote": "#111111",
                "quoteAuthor": "#6E6A62",
                "link": "#8A3324",
                "footer": "#9C978C",
                "slideNumber": "#9C978C",
                "footnote": "#6E6A62",
                "tableSeparator": "#D8D3C8",
                "codeColors": ["#8A3324", "#9C978C", "#3F6B3F", "#8A6D1F", "#2B2B2B"],
                "overrides": { "header.strong": "#8A3324", "header.emphasis": "#6E6A62" }
              }
            }
          ],
          "identifier": "ink", "name": "Ink"
        }
        """
    }
}
