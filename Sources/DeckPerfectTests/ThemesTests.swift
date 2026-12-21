import Foundation
import CoreText
import DeckPerfect

/// The four signature themes (Zodiak, Folio, Signal, Rally): they load, every
/// variant resolves, names are case-insensitive, `theme: Name, n` picks the
/// variant, and the text is legible on every background.
func runThemesTests(_ t: TestRunner) {
    t.section("Signature themes")

    let signature = ["zodiak", "folio", "signal", "rally"]

    func deck(_ source: String) -> SlideDeck {
        DeckParser().parse(source, baseURL: URL(fileURLWithPath: "/tmp"))
    }

    /// WCAG 2.1 contrast ratio between two opaque colours.
    func contrast(_ a: ColorValue, _ b: ColorValue) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    t.test("the four themes are listed among the bundled ones") {
        for name in signature {
            t.isTrue(BuiltInThemes.names.contains(name), "\(name) is listed")
        }
    }

    t.test("each theme loads with its own identifier and four variants") {
        for name in signature {
            let theme = try BuiltInThemes.theme(named: name)
            t.equal(theme.identifier, name, "identifier of \(name)")
            t.equal(theme.variants.count, 4, "variants of \(name)")
            t.equal(Set(theme.variants.map(\.name)).count, 4, "distinct variant names in \(name)")
        }
    }

    t.test("every variant resolves a full stylesheet in every context") {
        let contexts: [SlideAttributes] = [
            SlideAttributes(),
            SlideAttributes(onlyHeaders: true),
            SlideAttributes(onlyQuote: true),
            SlideAttributes(hasRightImage: true),
            SlideAttributes(onlyHeaders: true, hasLeftImage: true),
            SlideAttributes(hasFooter: true, is4by3: true),
        ]
        for name in signature {
            let theme = try BuiltInThemes.theme(named: name)
            for index in theme.variants.indices {
                let resolver = StylesheetResolver(theme: theme, variantIndex: index)
                t.equal(resolver.variant.name, theme.variants[index].name, "\(name) variant \(index + 1)")
                for context in contexts {
                    let sheet = resolver.stylesheet(for: context)
                    t.isTrue(sheet.style(.header(1)).size > sheet.style(.paragraph).size,
                             "\(name)/\(index + 1): h1 larger than the body")
                    t.equal(sheet.backgroundColor, theme.variants[index].backgroundColor,
                            "\(name)/\(index + 1): background")
                    t.equal(sheet.codeColors.count, 5, "\(name)/\(index + 1): five code colours")
                }
            }
        }
    }

    t.test("the four themes do not share their typography") {
        let fonts = try signature.map { name -> String in
            let sheet = StylesheetResolver(theme: try BuiltInThemes.theme(named: name))
                .stylesheet(for: SlideAttributes())
            return sheet.style(.header(1)).fontName + "|" + sheet.style(.paragraph).fontName
        }
        t.equal(Set(fonts).count, 4, "four distinct header/body pairings")
    }

    t.test("theme names are case-insensitive") {
        for spelling in ["Zodiak", "ZODIAK", "zodiak", " zodiak "] {
            t.equal(try BuiltInThemes.theme(named: spelling).identifier, "zodiak", spelling)
        }
        t.equal(try BuiltInThemes.theme(named: "Folio").identifier, "folio")
        t.equal(try BuiltInThemes.theme(named: "SIGNAL").identifier, "signal")
        t.equal(try BuiltInThemes.theme(named: "Rally").identifier, "rally")
    }

    t.test("canonicalName normalises known names and rejects unknown ones") {
        t.equal(BuiltInThemes.canonicalName("Zodiak"), "zodiak")
        t.equal(BuiltInThemes.canonicalName("Ink"), "ink")
        t.equal(BuiltInThemes.canonicalName("Fira"), nil)
        t.equal(BuiltInThemes.canonicalName(""), nil)
    }

    t.test("theme: Zodiak, 2 in the deck selects Zodiak's second variant") {
        let parsed = deck("theme: Zodiak, 2\n\n# Title")
        let resolver = try DeckPerfect.stylesheetResolver(for: parsed, configuration: .init())
        let zodiak = try BuiltInThemes.theme(named: "zodiak")
        t.equal(resolver.themeName, zodiak.name)
        t.equal(resolver.variant.name, zodiak.variants[1].name)
    }

    t.test("theme: rally without a number selects the first variant") {
        let resolver = try DeckPerfect.stylesheetResolver(for: deck("theme: rally\n\n# Go"),
                                                         configuration: .init())
        t.equal(resolver.variant.name, try BuiltInThemes.theme(named: "rally").variants[0].name)
    }

    t.test("-t and -v win over the deck's theme command") {
        var configuration = DeckPerfect.Configuration()
        configuration.themeName = "Signal"
        configuration.variantIndex = 2
        let resolver = try DeckPerfect.stylesheetResolver(for: deck("theme: Zodiak, 2\n\n# T"),
                                                         configuration: configuration)
        let signal = try BuiltInThemes.theme(named: "signal")
        t.equal(resolver.themeName, signal.name)
        t.equal(resolver.variant.name, signal.variants[2].name)
    }

    t.test("text meets WCAG AA on every variant") {
        let body: [StyleRole] = [.paragraph, .strong, .emphasis, .link, .listItem,
                                 .quoteAuthor, .footer, .slideNumber, .footnote,
                                 .tableCell, .tableHeader, .code]
        let large: [StyleRole] = [.header(1), .header(2), .header(3), .blockQuote]
        for name in signature {
            let theme = try BuiltInThemes.theme(named: name)
            for index in theme.variants.indices {
                let sheet = StylesheetResolver(theme: theme, variantIndex: index)
                    .stylesheet(for: SlideAttributes())
                let background = sheet.backgroundColor
                let label = "\(name)/\(theme.variants[index].name)"
                for role in body {
                    let ratio = contrast(sheet.style(role).color, background)
                    t.isTrue(ratio >= 4.5, "\(label) \(role.key): \(String(format: "%.2f", ratio)) < 4.5")
                }
                for role in large {
                    let ratio = contrast(sheet.style(role).color, background)
                    t.isTrue(ratio >= 3, "\(label) \(role.key): \(String(format: "%.2f", ratio)) < 3")
                }
                for key in ["header.strong", "header.emphasis"] {
                    guard let color = sheet.overrides[key]?.color else {
                        t.fail("\(label): no \(key) override"); continue
                    }
                    let ratio = contrast(color, background)
                    t.isTrue(ratio >= 3, "\(label) \(key): \(String(format: "%.2f", ratio)) < 3")
                }
                for (slot, color) in sheet.codeColors.enumerated() {
                    let minimum = slot == 1 ? 3.0 : 4.5   // slot 1 is the comment
                    let ratio = contrast(color, background)
                    t.isTrue(ratio >= minimum,
                             "\(label) code colour \(slot): \(String(format: "%.2f", ratio)) < \(minimum)")
                }
            }
        }
    }

    t.test("the theme fonts are in the free-font catalogue") {
        for family in ["Zodiak", "Newsreader", "DM Sans", "Space Grotesk", "IBM Plex Sans",
                       "IBM Plex Mono", "League Gothic", "Barlow", "Space Mono"] {
            let entry = OpenFontCatalog.entry(forFontNamed: family)
            t.equal(entry?.family, family, family)
            t.isFalse(entry?.systemFallbacks.isEmpty ?? true, "\(family) has system fallbacks")
        }
        t.equal(OpenFontCatalog.entry(forFontNamed: "IBMPlexSans-Bold")?.family, "IBM Plex Sans")
        t.equal(OpenFontCatalog.entry(forFontNamed: "IBMPlexSerif-Bold")?.family, "IBM Plex Serif")
    }

    t.test("a centred text block spans the whole width, so it is centred on the slide") {
        func block(_ alignment: CTTextAlignment, width: CGFloat) -> TextBlock {
            var align = alignment
            let paragraph = withUnsafeMutablePointer(to: &align) { p in
                CTParagraphStyleCreate([CTParagraphStyleSetting(
                    spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p)], 1)
            }
            let string = NSAttributedString(string: "Short", attributes: [
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
                NSAttributedString.Key(kCTFontAttributeName as String):
                    CTFontCreateWithName("Helvetica" as CFString, 40, nil),
            ])
            return TextBlock(attributed: string, width: width)
        }
        t.equal(block(.center, width: 800).size.width, 800, "centred: full width")
        t.equal(block(.right, width: 800).size.width, 800, "right: full width")
        t.isTrue(block(.left, width: 800).size.width < 200, "left: as wide as the text")
        t.isTrue(block(.center, width: .greatestFiniteMagnitude).size.width < 200,
                 "unbounded measuring keeps the natural width")
    }


    t.test("a small header under a large one clears the descenders of the large one") {
        func node(_ level: Int, size: CGFloat) -> SlideNode {
            let string = NSAttributedString(string: "Type", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String):
                    CTFontCreateWithName("Helvetica" as CFString, size, nil),
            ])
            return TextSlideNode(kind: .header(level), block: TextBlock(attributed: string, width: 800),
                                 referenceFontSize: size)
        }
        let layout = TitilliumLayoutProvider()
        // A 92 pt title over a 20 pt label: 0.42 × 20 would leave 8 pt, less than
        // the descenders of the title.
        t.isTrue(layout.spacing(from: node(1, size: 92), to: node(2, size: 20)) >= 0.25 * 92,
                 "the gap follows the larger header")
        // Two comparable headers keep the usual rule: 0.42 × the following size.
        t.close(Double(layout.spacing(from: node(1, size: 58), to: node(2, size: 44))),
                Double(0.42 * 44), 0.01, "plain title and subtitle unchanged")
    }

}
