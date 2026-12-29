import Foundation
import AppKit
import CoreGraphics
import CoreText
import DeckPerfect

let t = TestRunner()
let tmp = URL(fileURLWithPath: "/tmp")

func parse(_ source: String) -> SlideDeck {
    DeckParser().parse(source, baseURL: tmp)
}

func laidOut(_ source: String, theme: String = "plain", buildStep: Int? = nil) throws -> SlideLayoutResult {
    let deck = parse(source)
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: theme))
    let slide = buildStep.map { deck.slides[0].atBuildStep($0) } ?? deck.slides[0]
    let hasFooter = !(slide.options.footerText?.isEmpty ?? true)
    let sheet = resolver.stylesheet(for: slide.attributes(deck: deck.options, hasFooter: hasFooter))
    return SlideLayout(slide: slide, sheet: sheet, deck: deck.options,
                       images: ImageLoader(baseURL: tmp), totalSlides: deck.slides.count).layout()
}

// MARK: - Markdown

t.section("Markdown")

t.test("the --- separator splits the slides") {
    t.equal(parse("# One\n\n---\n\n# Two").slides.count, 2)
}

t.test("a separator inside a fence does not split") {
    t.equal(parse("# Code\n\n```\n---\n```").slides.count, 1)
}

t.test("the leading metadata") {
    let deck = parse("theme: Dark, 2\nslidenumbers: true\nfooter: foot\n\n# Title")
    t.equal(deck.options.themeName, "Dark")
    t.equal(deck.options.themeVariant, 2)
    t.equal(deck.slides[0].options.displaySlideNumber, true)
    t.equal(deck.slides[0].options.footerText, "foot")
}

t.test("a slide directive beats a document one") {
    let deck = parse("autoscale: false\n\n# One\n\n---\n\n[.autoscale: true]\n\n# Two")
    t.equal(deck.slides[0].options.autoscale, false)
    t.equal(deck.slides[1].options.autoscale, true)
}

t.test("the inline styles") {
    let nodes = InlineParser().parse("a **b** c *d* `e` ~~f~~ [g](http://h)")
    t.equal(nodes.plainText, "a b c d e f g")
    func has(_ check: (Inline) -> Bool) -> Bool { nodes.contains(where: check) }
    t.expect(has { if case .strong = $0 { return true }; return false }, "strong missing")
    t.expect(has { if case .emphasis = $0 { return true }; return false }, "emphasis missing")
    t.expect(has { if case .code = $0 { return true }; return false }, "code missing")
    t.expect(has { if case .strikethrough = $0 { return true }; return false }, "strikethrough missing")
    t.expect(has { if case .link = $0 { return true }; return false }, "link missing")
}

t.test("the image modifiers") {
    let ref = ImageRef(url: "a.png", alt: "left, fit, filtered, 60%, description")
    t.equal(ref.placement, .left)
    t.expect(ref.fit, "fit not recognised")
    t.expect(ref.filtered, "filtered not recognised")
    t.equal(ref.scalePercent, 60)
    t.equal(ref.alt, "description")
}

t.test("the author of a quote sits outside the quote") {
    let blocks = BlockParser().parse("> a quote\n\n-- author")
    t.equal(blocks.count, 1)
    guard case .quote(let quote)? = blocks.first else { return t.record("expected a quote block") }
    t.equal(quote.content.plainText, "a quote")
    t.equal(quote.author?.plainText, "author")
}

t.test("the columns become one group") {
    let groups = parse("# Title\n\n[.column]\n\na\n\n[.column]\n\nb").slides[0].groups
    t.equal(groups.count, 2)
    guard case .columns(let columns) = groups[1] else { return t.record("expected a column group") }
    t.equal(columns.count, 2)
}

t.test("tables with alignment") {
    let blocks = BlockParser().parse("| a | b |\n|:--|--:|\n| 1 | 2 |")
    guard case .table(let table)? = blocks.first else { return t.record("expected a table") }
    t.equal(table.header.count, 2)
    t.equal(table.rows.count, 1)
    t.equal(table.alignments, [.left, .right])
}

t.test("code-highlight accepts ranges") {
    let deck = parse("[.code-highlight: 2-3, 5]\n\n```swift\na\nb\nc\nd\ne\n```")
    guard case .code(let code)? = deck.slides[0].foreground.first else {
        return t.record("expected a code block")
    }
    t.equal(code.highlightedLines, [2, 3, 5])
}

t.test("presenter notes do not enter the foreground") {
    let slide = parse("# One\n\n^ a note").slides[0]
    t.equal(slide.presenterNotes.count, 1)
    t.equal(slide.foreground.count, 1)
}

// MARK: - Stylesheet

t.section("Stylesheet")

t.test("the order of the group keys") {
    let attributes = SlideAttributes(onlyHeaders: true, hasLeftImage: true,
                                     hasFooter: true, is4by3: true)
    t.equal(attributes.groupKeys,
            ["base", "4-by-3", "has-footer", "split", "only-header", "split.only-header"])
}

t.test("partial insets do not clear the other sides") {
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain"))
    let base = resolver.stylesheet(for: SlideAttributes())
    let footed = resolver.stylesheet(for: SlideAttributes(hasFooter: true))
    t.equal(footed.contentInsets.left, base.contentInsets.left, "left")
    t.equal(footed.contentInsets.right, base.contentInsets.right, "right")
    t.expect(footed.contentInsets.bottom < base.contentInsets.bottom, "bottom not reduced")
}

t.test("only-header enlarges the headers") {
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain"))
    let base = resolver.stylesheet(for: SlideAttributes()).style(.header(1)).size
    let big = resolver.stylesheet(for: SlideAttributes(onlyHeaders: true)).style(.header(1)).size
    t.expect(big > base, "expected \(big) > \(base)")
}

t.test("split shrinks the body") {
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain"))
    let base = resolver.stylesheet(for: SlideAttributes()).style(.paragraph).size
    let split = resolver.stylesheet(for: SlideAttributes(hasLeftImage: true)).style(.paragraph).size
    t.expect(split < base, "expected \(split) < \(base)")
}

t.test("headers inherit the font from the previous level") {
    let sheet = StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain"))
        .stylesheet(for: SlideAttributes())
    t.equal(sheet.style(.header(6)).fontName, sheet.style(.header(1)).fontName)
    t.expect(sheet.style(.header(6)).size < sheet.style(.header(1)).size, "h6 not smaller than h1")
}

t.test("the variants change the background") {
    let theme = try BuiltInThemes.theme(named: "plain")
    let first = StylesheetResolver(theme: theme, variantIndex: 0)
        .stylesheet(for: SlideAttributes()).backgroundColor
    let second = StylesheetResolver(theme: theme, variantIndex: 1)
        .stylesheet(for: SlideAttributes()).backgroundColor
    t.expect(first != second, "the two variants share one background")
}

t.test("the permissive JSON of the theme files") {
    let theme = try ThemeLoader().load("""
    {
      // comment
      "stylesheet": { "base": { "style": { "paragraph": { "size": 20, } }, } },
      "variants": [ { "name": "a", "base": { "backgroundColor": "#FFFFFF" } }, ],
      "identifier": "t", "name": "T"
    }
    """)
    t.equal(theme.identifier, "t")
    t.equal(StylesheetResolver(theme: theme).stylesheet(for: SlideAttributes()).style(.paragraph).size, 20)
}

t.test("parsing colours") {
    t.equal(ColorValue("#fff"), ColorValue("#FFFFFF"))
    t.equal(ColorValue("#000000FF"), ColorValue.black)
    t.expect(ColorValue("not-a-colour") == nil, "an invalid string was accepted")
    t.expect(ColorValue("#FFFFFF")!.isLight, "white not recognised as light")
    t.expect(!ColorValue("#101010")!.isLight, "near black recognised as light")
}

// MARK: - Layout

t.section("Layout")

t.test("the spacing is baseline → cap-height") {
    let result = try laidOut("# Title\n\nA paragraph.")
    t.equal(result.content.count, 2)
    guard result.content.count == 2 else { return }
    let header = result.content[0]
    let paragraph = result.content[1]
    let gap = (paragraph.origin.y + paragraph.node.topToCapHeight)
        - (header.origin.y + header.node.topToLastBaseline)
    t.close(Double(gap), 1.05 * Double(paragraph.node.referenceFontSize), 0.6, "gap")
}

t.test("SlideDrawer draws the slide into a bitmap context") {
    let result = try laidOut("# Title\n\nA paragraph.")
    let width = Int(result.size.width), height = Int(result.size.height)
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return t.fail("context not created") }
    SlideDrawer(images: ImageLoader(baseURL: tmp), debugFrames: false)
        .draw(result, in: ctx, canvasSize: result.size)
    guard let image = ctx.makeImage() else { return t.fail("no image") }
    t.equal(image.width, width)
    t.equal(image.height, height)
}

t.test("autoscale brings the overflow within tolerance") {
    let body = (1...40).map { "- line number \($0) with enough text to fill it up" }
        .joined(separator: "\n")
    let result = try laidOut("[.autoscale: true]\n\n# Plenty of text\n\n\(body)")
    t.expect(result.didAutoscale, "autoscale did not kick in")
    t.expect(result.appliedScale < 1, "scale not reduced: \(result.appliedScale)")
    t.expect(result.overflow <= 1.0, "overflow left over \(result.overflow)")
}

t.test("without autoscale the content overflows") {
    let body = (1...40).map { "- line number \($0) with enough text to fill it up" }
        .joined(separator: "\n")
    let result = try laidOut("# Plenty of text\n\n\(body)")
    t.expect(!result.didAutoscale, "autoscale kicked in without a directive")
    t.expect(result.overflow > 1.0, "overflow not detected")
}

t.test("the content stays inside the insets") {
    let deck = parse("# Title\n\nA test paragraph.")
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain"))
    let sheet = resolver.stylesheet(for: deck.slides[0].attributes(deck: deck.options, hasFooter: false))
    let result = try laidOut("# Title\n\nA test paragraph.")
    for item in result.content {
        t.close(Double(item.origin.x), Double(sheet.contentInsets.left), 0.01, "origin x")
        t.expect(item.origin.x + item.node.size.width
                    <= result.size.width - sheet.contentInsets.right + 0.5,
                 "the node spills out on the right")
    }
}

t.test("a split image halves the content area") {
    let result = try laidOut("![left](a.png)\n\n# Title\n\nText.")
    for item in result.content {
        t.expect(item.origin.x >= result.size.width / 2,
                 "node at x=\(item.origin.x), half the slide \(result.size.width / 2)")
    }
}

t.test("the columns sit side by side") {
    let result = try laidOut("[.column]\n\nfirst\n\n[.column]\n\nsecond")
    t.equal(result.content.count, 2)
    guard result.content.count == 2 else { return }
    t.expect(result.content[0].origin.x != result.content[1].origin.x, "the columns overlap")
    t.close(Double(result.content[0].origin.y), Double(result.content[1].origin.y), 0.01, "y")
}

t.test("only-quote centres vertically") {
    let result = try laidOut("> a short quote")
    guard let first = result.content.first else { return t.record("no node") }
    t.expect(first.origin.y > result.size.height * 0.2,
             "the quote is not centred, y=\(first.origin.y)")
}

// MARK: - Render

t.section("Render")

func withTemporaryDirectory(_ body: (URL) throws -> Void) rethrows {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

t.test("one page per slide") {
    try withTemporaryDirectory { directory in
        let input = directory.appendingPathComponent("deck.md")
        try "theme: Dark\nslidenumbers: true\n\n# One\n\n---\n\n# Two\n\nWith some text."
            .write(to: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("deck.pdf")
        let report = try DeckPerfect.render(markdownAt: input, to: output)
        t.equal(report.slidesRendered, 2)
        t.equal(CGPDFDocument(output as CFURL)?.numberOfPages, 2)
    }
}

t.test("--notes adds a page") {
    try withTemporaryDirectory { directory in
        let input = directory.appendingPathComponent("deck.md")
        try "# One\n\n^ a note".write(to: input, atomically: true, encoding: .utf8)
        var configuration = DeckPerfect.Configuration()
        configuration.includePresenterNotes = true
        let output = directory.appendingPathComponent("deck.pdf")
        _ = try DeckPerfect.render(markdownAt: input, to: output, configuration: configuration)
        t.equal(CGPDFDocument(output as CFURL)?.numberOfPages, 2)
    }
}

t.test("missing images are reported") {
    try withTemporaryDirectory { directory in
        let input = directory.appendingPathComponent("deck.md")
        try "![](missing.png)\n\n# One".write(to: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("deck.pdf")
        let report = try DeckPerfect.render(markdownAt: input, to: output)
        t.equal(report.missingImages, ["missing.png"])
    }
}

t.test("the 4:3 ratio changes the page size") {
    try withTemporaryDirectory { directory in
        let input = directory.appendingPathComponent("deck.md")
        try "aspect-ratio: 4:3\n\n# One".write(to: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("deck.pdf")
        _ = try DeckPerfect.render(markdownAt: input, to: output)
        let box = CGPDFDocument(output as CFURL)?.page(at: 1)?.getBoxRect(.mediaBox)
        t.equal(box?.width, 1024)
        t.equal(box?.height, 768)
    }
}

t.section("Free fonts")

t.test("the catalogue recognises the PostScript names of the theme fonts") {
    for name in ["Inter-SemiBold", "FiraCode-Regular", "Fraunces72ptSuperSoft-BlackItalic",
                 "NewsreaderRoman-72ptExtraBold", "DMSans-40pt-Bold", "Cyrulik-SharpBold",
                 "PixelifySans-Medium", "TrimPoster-ExtraCompressed", "Vollkorn-ExtraBoldItalic"] {
        t.expect(OpenFontCatalog.entry(forFontNamed: name) != nil, "\(name) is not in the catalogue")
    }
}

t.test("the longer prefix beats the shorter one") {
    t.equal(OpenFontCatalog.entry(forFontNamed: "AnybodyUltraCondensed-Bold")?.openFamily,
            "Anybody UltraCondensed")
    t.equal(OpenFontCatalog.entry(forFontNamed: "Anybody-Black")?.openFamily, "Anybody")
    t.equal(OpenFontCatalog.entry(forFontNamed: "OstrichSansInline-Regular")?.openFamily,
            "Ostrich Sans Inline")
    t.equal(OpenFontCatalog.entry(forFontNamed: "OstrichSans-Heavy")?.openFamily, "Ostrich Sans")
}

t.test("the style is extracted from the PostScript suffix") {
    t.equal(OpenFontCatalog.style(ofFontNamed: "Inter-SemiBold").weight, .semibold)
    t.equal(OpenFontCatalog.style(ofFontNamed: "Vollkorn-ExtraBoldItalic").weight, .heavy)
    t.expect(OpenFontCatalog.style(ofFontNamed: "Vollkorn-ExtraBoldItalic").italic, "the italic is missing")
    t.equal(OpenFontCatalog.style(ofFontNamed: "Fraunces144pt-Black").weight, .black)
    t.equal(OpenFontCatalog.style(ofFontNamed: "Inter-ExtraLight-BETA").weight, .ultralight)
    t.equal(OpenFontCatalog.style(ofFontNamed: "SpaceMono-Regular").weight, .regular)
    t.expect(!OpenFontCatalog.style(ofFontNamed: "SpaceMono-Regular").italic, "one italic too many")
}

t.test("only Trim Mono and Trim Poster are left without a free equivalent") {
    let blocked = Set(OpenFontCatalog.entries.filter { $0.origin == .lookalike }.map(\.family))
    t.equal(blocked, ["Trim Mono", "Trim Poster"])
}

t.test("exists() does not pass Helvetica off as a font that is not there") {
    let resolver = FontResolver()
    t.expect(!resolver.isInstalled("No Font By This Name"), "a made-up font was taken as existing")
    t.expect(resolver.isInstalled("Helvetica Neue"), "Helvetica Neue should be there")
}

t.test("the closest face: slant first, then the nearest weight") {
    let faces: [(weight: Double, italic: Bool)] = [(0, false), (0.4, false), (0, true), (0.4, true)]
    t.equal(FontResolver.closestFace(faces, weight: 0.4, italic: false), 1)
    t.equal(FontResolver.closestFace(faces, weight: 0.3, italic: true), 3)
    // A face of the wrong slant loses even when its weight is exact.
    t.equal(FontResolver.closestFace([(0.4, true), (-0.4, false)], weight: 0.4, italic: false), 1)
    t.equal(FontResolver.closestFace([], weight: 0, italic: false), nil)
}

t.test("a family whose best CoreText match is another family is still found") {
    // CoreText's best match for «Anybody ExtraExpanded» is a face of «Anybody».
    // Runs only where the font is installed (Scripts/fetch-open-fonts.sh).
    let probe = CTFontDescriptorCreateWithAttributes(
        [kCTFontFamilyNameAttribute: "Anybody ExtraExpanded"] as CFDictionary)
    let installed = (CTFontDescriptorCreateMatchingFontDescriptors(probe, nil) as? [CTFontDescriptor] ?? [])
        .contains { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String == "Anybody ExtraExpanded" }
    guard installed else { return }
    let resolver = FontResolver()
    t.expect(resolver.isInstalled("Anybody ExtraExpanded"), "the installed family was taken as missing")
    let font = resolver.font(named: "AnybodyExtraExpanded-Bold", size: 20, weight: .bold, italic: false)
    t.equal(CTFontCopyFamilyName(font) as String, "Anybody ExtraExpanded")
    t.expect(resolver.reportResolutions().isEmpty, "it should not have needed a substitute")
}

t.test("a missing font falls back on the catalogue and keeps its weight") {
    let resolver = FontResolver()
    // Trim Mono is commercial, so it is missing even where the free fonts are installed.
    let font = resolver.font(named: "TrimMono-Bold", size: 40, weight: .regular, italic: false)
    let traits = CTFontGetSymbolicTraits(font)
    t.expect(traits.contains(.traitBold), "the bold of the PostScript name was lost")
    let resolution = resolver.reportResolutions().first
    t.equal(resolution?.requested, "TrimMono-Bold")
    t.expect(resolution?.isGenericFallback == false, "it should not have ended on the system font")
}

t.test("--no-open-fonts skips the catalogue") {
    let resolver = FontResolver()
    resolver.usesOpenFontCatalog = false
    _ = resolver.font(named: "TrimMono-Regular", size: 40, weight: .regular, italic: false)
    t.expect(resolver.reportResolutions().first?.isGenericFallback == true,
             "without the catalogue it should have used the system font")
}

t.test("an explicit substitution beats the catalogue") {
    let resolver = FontResolver()
    resolver.substitutions = ["FiraCode-Regular": "Courier New"]
    let font = resolver.font(named: "FiraCode-Regular", size: 20, weight: .regular, italic: false)
    t.equal(CTFontCopyFamilyName(font) as String, "Courier New")
}

t.section("Image filters")

t.test("the modifiers are read from the alternative text") {
    let ref = ImageRef(url: "a.jpg", alt: "left vivid saturation(0.9) vignette(-0.5) alpha(0.6)")
    t.equal(ref.placement, .left)
    t.equal(ref.modifiers.preset, .vivid)
    t.equal(ref.modifiers.saturation, 0.9)
    t.equal(ref.modifiers.vignette, -0.5)
    t.equal(ref.opacity, 0.6)
    t.equal(ref.alt, "")
}

t.test("alt(...) keeps the text, the modifiers stay out") {
    let ref = ImageRef(url: "a.jpg", alt: "right fit alt(A bar chart) bn")
    t.equal(ref.alt, "A bar chart")
    t.equal(ref.placement, .right)
    t.expect(ref.fit, "fit lost")
    t.equal(ref.modifiers.preset, .blackAndWhite)
}

t.test("commas and spaces are both separators") {
    let commas = ImageRef(url: "a.jpg", alt: "left, fit, 250%")
    let spaces = ImageRef(url: "a.jpg", alt: "left fit 250%")
    t.equal(commas.placement, spaces.placement)
    t.equal(commas.scalePercent, 250)
    t.equal(spaces.scalePercent, 250)
}

t.test("two images in one paragraph are two blocks") {
    let deck = parse("![left](a.png)\n![right](b.png)\n\n# Title")
    t.equal(deck.slides.first?.splitImages.count, 2)
}

t.test("an explicit modifier replaces the theme filter") {
    let plain = ImageRef(url: "a.jpg", alt: "")
    t.expect(!plain.modifiers.replacesThemeFilter, "with no modifiers it replaces nothing")
    let noir = ImageRef(url: "a.jpg", alt: "noir")
    t.expect(noir.modifiers.replacesThemeFilter, "noir must replace the theme filter")
}

t.test("blended has the semantics of NSColor") {
    let grey = ColorValue.black.blended(0.5, with: .white)
    t.close(Double(grey.red), 0.5, 0.001)
    let unchanged = ColorValue.black.blended(0, with: .white)
    t.equal(unchanged, .black)
}

t.test("effectScaleFactor is image / target") {
    t.close(Double(ThemeImageFilter.effectScaleFactor(imageHeight: 2160, targetHeight: 720)), 3, 0.0001)
    t.close(Double(ThemeImageFilter.effectScaleFactor(imageHeight: 720, targetHeight: 0)), 1, 0.0001)
}

t.test("the stylesheet builds the filter the theme declares") {
    var sheet = Stylesheet()
    sheet.backgroundColor = ColorValue("#101418")!
    t.expect(sheet.imageFilter == nil, "with no identifier there is no filter")
    sheet.filterIdentifier = "titillium"
    t.equal(sheet.imageFilter?.identifier, .titillium)
    sheet.filterIdentifier = "contrastSafeDuotone"
    t.equal(sheet.imageFilter?.identifier, .contrastSafeDuotone)
    sheet.filterIdentifier = "does-not-exist"
    t.expect(sheet.imageFilter == nil, "an unknown identifier must not create a filter")
}

t.test("the filters produce an image of the same size") {
    let size = 64
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let source = { () -> CGImage? in
              ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
              ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
              return ctx.makeImage()
          }() else { t.record("could not create the test image"); return }

    let loader = ImageLoader(baseURL: tmp)
    for identifier in ImageFilterIdentifier.allCases {
        let filter = ThemeImageFilter(identifier: identifier,
                                      backgroundColor: ColorValue("#223344")!,
                                      tintColor: ColorValue("#6200EE"))
        let out = loader.process(source, filter: filter, modifiers: ImageModifiers(),
                                 targetHeight: 32)
        t.equal(out.width, size, identifier.rawValue)
        t.equal(out.height, size, identifier.rawValue)
    }

    var modifiers = ImageModifiers()
    modifiers.preset = .vivid
    modifiers.vignette = -0.5
    modifiers.sepia = 0.3
    modifiers.sharpen = 0.4
    modifiers.blur = 0.2
    let out = loader.process(source, filter: nil, modifiers: modifiers, targetHeight: 32)
    t.equal(out.width, size)
    t.equal(out.height, size)
}


// MARK: - Syntax parity

t.section("Syntax parity")

func blocks(_ source: String) -> [Block] {
    parse(source).slides[0].foreground
}

func plainText(_ nodes: [Inline]) -> String {
    nodes.map(\.plainText).joined()
}

func containsLineBreak(_ nodes: [Inline]) -> Bool {
    nodes.contains { if case .lineBreak = $0 { return true }; return false }
}

t.test("an unimplemented directive does not void the ones that follow") {
    let deck = parse("code-language: swift\ntheme: dark\n\n# Title")
    t.equal(deck.options.themeName, "dark")
    t.equal(deck.slides[0].options.defaultCodeLanguage, "swift")
    t.equal(deck.slides[0].foreground.count, 1)
}

t.test("an unknown directive is reported, not rendered") {
    let deck = parse("madeup: x\ntheme: dark\n\n# Title")
    t.equal(deck.options.themeName, "dark")
    t.isTrue(deck.warnings.contains { $0.contains("madeup") })
    t.equal(deck.slides[0].foreground.count, 1)
}

t.test("background-image applies to every slide") {
    let deck = parse("background-image: background.jpg\n\n# One\n\n---\n\n# Two")
    t.equal(deck.slides[0].backgroundImages.first?.url, "background.jpg")
    t.equal(deck.slides[1].backgroundImages.first?.url, "background.jpg")
}

t.test("a slide background beats the global one") {
    let deck = parse("background-image: global.jpg\n\n![](local.jpg)\n\n# One")
    t.equal(deck.slides[0].backgroundImages.count, 1)
    t.equal(deck.slides[0].backgroundImages.first?.url, "local.jpg")
}

t.test("content inside an HTML comment never reaches the PDF") {
    let b = blocks("# One\n\n<!--\nsecret\n-->\n\nvisible")
    t.equal(b.count, 2)
    t.isFalse(b.contains { if case .paragraph(let n) = $0 { return plainText(n).contains("secret") }; return false })
}

t.test("a one-line HTML comment disappears from the text") {
    let b = blocks("before <!-- note --> after")
    guard case .paragraph(let nodes)? = b.first else { return t.fail("no paragraph") }
    t.equal(plainText(nodes).trimmingCharacters(in: .whitespaces), "before  after")
}

t.test("a comment inside a code block stays") {
    let b = blocks("```html\n<!-- visible -->\n```")
    guard case .code(let code)? = b.first else { return t.fail("no code") }
    t.equal(code.lines.first, "<!-- visible -->")
}

t.test("a hand-written line break in a paragraph is honoured") {
    let b = blocks("One line\nand another.")
    guard case .paragraph(let nodes)? = b.first else { return t.fail("no paragraph") }
    t.isTrue(containsLineBreak(nodes))
}

t.test("<br> breaks a line in a header") {
    let b = blocks("# Title<br>broken")
    guard case .header(_, _, let nodes)? = b.first else { return t.fail("no header") }
    t.isTrue(containsLineBreak(nodes))
    t.isFalse(plainText(nodes).contains("<br>"))
}

t.test("<br /> and <br/> count as <br>") {
    t.isTrue(containsLineBreak(InlineParser().parse("a<br/>b")))
    t.isTrue(containsLineBreak(InlineParser().parse("a<br />b")))
}

t.test("Slack-style emoji become characters") {
    t.equal(plainText(InlineParser().parse(":cat:")), "🐱")
    t.equal(plainText(InlineParser().parse("hi :+1: and :sunny:")), "hi 👍 and ☀️")
}

t.test("an unknown emoji name stays literal") {
    t.equal(plainText(InlineParser().parse(":nosuch_emoji:")), ":nosuch_emoji:")
}

t.test("a colon in ordinary text does not become an emoji") {
    t.equal(plainText(InlineParser().parse("at 10:30: we leave")), "at 10:30: we leave")
}

t.test("corner-radius() on a single image") {
    let ref = ImageRef(url: "x.png", alt: "left corner-radius(24)")
    t.equal(ref.cornerRadius, 24)
    t.equal(ref.alt, "")
}

t.test("[fit] marks the header and disappears from the text") {
    let b = blocks("# [fit] Large")
    guard case .header(let level, let fit, let nodes)? = b.first else { return t.fail("no header") }
    t.equal(level, 1)
    t.isTrue(fit)
    t.equal(plainText(nodes).trimmingCharacters(in: .whitespaces), "Large")
}

t.test("fit-header applies [fit] to the given levels") {
    let b = blocks("fit-header: #\n\n# Large\n\n## Normal")
    guard case .header(_, let fitOne, _) = b[0], case .header(_, let fitTwo, _) = b[1] else {
        return t.fail("headers missing")
    }
    t.isTrue(fitOne)
    t.isFalse(fitTwo)
}

t.test("a [fit] header is grown to the usable width") {
    let fitted = try laidOut("# [fit] Hello")
    let plainSize = try laidOut("# Hello")
    guard let a = fitted.content.first?.node.size.width,
          let b = plainSize.content.first?.node.size.width else { return t.fail("no nodes") }
    t.isTrue(a > b)
}

t.test("<a name=\"x\"/> declares an anchor and does not show in the text") {
    let slide = parse("# Title\n\nbefore <a name=\"target\"/> after").slides[0]
    t.equal(slide.anchors, ["target"])
    guard case .paragraph(let content)? = slide.foreground.last else {
        return t.fail("the paragraph is missing")
    }
    t.equal(plainText(content), "before  after")
}

t.test("an anchor may also use </a>, single quotes or id") {
    t.equal(parse("<a name=\"one\"></a>\n\n# T").slides[0].anchors, ["one"])
    t.equal(parse("<a name='two' />\n\n# T").slides[0].anchors, ["two"])
    t.equal(parse("<a id=\"three\"/>\n\n# T").slides[0].anchors, ["three"])
    t.isTrue(parse("# T\n\n<a href=\"x\">y</a>").slides[0].anchors.isEmpty,
             "an <a href> is not an anchor")
}

t.test("an anchor-only paragraph does not take away the only-header style") {
    let slide = parse("<a name=\"x\"/>\n\n# Header only").slides[0]
    t.isTrue(slide.hasOnlyHeaders, "the slide stays headers-only")
}

t.test("an anchor-only paragraph takes up no space") {
    let without = try laidOut("# Title\n\ntext")
    let with = try laidOut("<a name=\"x\"/>\n\n# Title\n\ntext")
    t.equal(with.content.count, without.content.count, "same number of nodes")
    t.close(with.content[0].origin.y, without.content[0].origin.y, 0.01, "same origin")
}

t.test("links become clickable annotations in the PDF") {
    let source = """
    # Link

    Go to [Google](https://google.com) or to the [end](#end).

    ---

    <a name="end"/>

    # End
    """
    let deck = parse(source)
    let url = tmp.appendingPathComponent("deckperfect-link-\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    let renderer = PDFRenderer(deck: deck,
                               resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                               images: ImageLoader(baseURL: tmp))
    let report = try renderer.render(to: url)
    t.isTrue(report.warnings.isEmpty, "no warnings: \(report.warnings.map(\.message))")

    let bytes = try Data(contentsOf: url)
    func count(_ needle: String) -> Int {
        guard let pattern = needle.data(using: .utf8) else { return 0 }
        var found = 0
        var from = bytes.startIndex
        while let range = bytes.range(of: pattern, in: from..<bytes.endIndex) {
            found += 1
            from = range.upperBound
        }
        return found
    }
    t.equal(count("/Subtype /Link"), 2, "two link annotations")
    t.equal(count("/S /URI"), 1, "one external action")
    t.equal(count("/Dest"), 1, "one internal jump")
}

t.test("a link to an anchor that is not there warns without breaking the PDF") {
    let deck = parse("# T\n\ngo to the [end](#end)")
    let url = tmp.appendingPathComponent("deckperfect-dangling-\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    let renderer = PDFRenderer(deck: deck,
                               resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                               images: ImageLoader(baseURL: tmp))
    let report = try renderer.render(to: url)
    t.equal(report.warnings.count, 1)
    t.isTrue(report.warnings.first?.message.contains("#end") ?? false,
             "the warning names the destination")
    // No dangling destination: it would be a broken reference in the PDF.
    let bytes = try Data(contentsOf: url)
    t.isFalse(bytes.range(of: Data("/Dest".utf8)) != nil, "no destination was written")
}

// MARK: - External engines

t.section("External engines")

t.test("an SVG length does not mistake the unit for an exponent") {
    t.close(SVGLength("24.888ex")!.value, 24.888, 0.0001)
    t.equal(SVGLength("24.888ex")!.unit, .ex)
    t.close(SVGLength("1.5e3")!.value, 1500, 0.0001)
    t.equal(SVGLength("1.5e3")!.unit, .none)
    t.close(SVGLength("-0.186ex")!.value, -0.186, 0.0001)
    t.close(SVGLength("12px")!.points(fontSize: 30, xHeight: 14), 12, 0.0001)
    t.close(SVGLength("2ex")!.points(fontSize: 30, xHeight: 14), 28, 0.0001)
    t.close(SVGLength("2em")!.points(fontSize: 30, xHeight: 14), 60, 0.0001)
}

t.test("the SVG path parser reads commands and arcs") {
    let box = SVGPathParser.path(from: "M 10 10 L 90 10 L 90 50 Z")
    t.close(box.boundingBox.minX, 10, 0.01)
    t.close(box.boundingBox.maxX, 90, 0.01)
    t.close(box.boundingBox.maxY, 50, 0.01)
    // Relative commands chained without repeating the letter.
    let chain = SVGPathParser.path(from: "m0 0 l10 0 10 0")
    t.close(chain.boundingBox.maxX, 20, 0.01)
    // An arc must produce a curve, not a straight line.
    let arc = SVGPathParser.path(from: "M 0 0 A 10 10 0 0 1 20 0")
    t.isTrue(arc.boundingBox.height > 1, "the arc has a height of its own")
    t.isFalse(SVGPathParser.path(from: "").isEmpty == false, "an empty `d` produces nothing")
}

t.test("an SVG is read with viewBox, shapes and transforms") {
    let source = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" \
         width="8.699ex" height="2.185ex" style="vertical-align: -0.186ex;">
      <defs><path id="a" d="M0 0 L10 0 L10 10 Z"/></defs>
      <g transform="translate(5,5) scale(2)"><use xlink:href="#a"/></g>
      <rect x="0" y="0" width="20" height="10" fill="#123456"/>
    </svg>
    """.replacingOccurrences(of: "\\\n", with: "\n")
    guard let image = SVGImage(data: Data(source.utf8)) else { return t.fail("SVG not parsed") }
    t.close(image.viewBox.width, 200, 0.001)
    t.close(image.viewBox.height, 100, 0.001)
    t.close(image.declaredWidth!.value, 8.699, 0.001)
    t.equal(image.declaredHeight!.unit, .ex)
    t.close(image.verticalAlign!.value, -0.186, 0.001)
    t.close(image.aspectRatio, 2, 0.001)
}

t.test("an SVG really draws its pixels") {
    let source = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">
      <rect x="0" y="0" width="10" height="10" fill="#ffffff"/>
    </svg>
    """
    let url = tmp.appendingPathComponent("deckperfect-svg-\(UUID().uuidString).svg")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(source.utf8).write(to: url)
    guard let raster = ImageLoader.rasterize(svgAt: url, longSide: 64) else {
        return t.fail("rasterisation failed")
    }
    t.equal(raster.width, 64)
    t.equal(raster.height, 64)
}

t.test("the CSS colours include rgb() and rgba()") {
    t.close(ColorValue(css: "rgb(255, 0, 0)")!.red, 1, 0.001)
    t.close(ColorValue(css: "rgba(0, 0, 255, 0.5)")!.alpha, 0.5, 0.001)
    t.close(ColorValue(css: "#0d1117")!.blue, 23.0 / 255, 0.001)
}

t.test("a highlight.js theme is read from its CSS") {
    let css = """
    /*! Theme: test */
    .hljs { color: #c9d1d9; background: #0d1117; }
    .hljs-keyword, .hljs-type { color: #ff7b72; }
    .hljs-comment { color: #8b949e; font-style: italic; }
    """
    guard let theme = HighlightTheme(name: "test", css: css) else {
        return t.fail("theme not parsed")
    }
    t.close(theme.background.red, 13.0 / 255, 0.001)
    t.close(theme.color(for: "keyword").red, 1, 0.001)
    t.isTrue(theme.isItalic("comment"), "comments are italic")
    t.isFalse(theme.isItalic("keyword"), "keywords are not")
    // An unknown scope falls back on the colour of plain text.
    t.close(theme.color(for: "nonexistent").red, theme.foreground.red, 0.001)
}

t.test("the HTML from highlight.js resolves into runs per line") {
    let markup = "<span class=\"hljs-keyword\">let</span> x = "
        + "<span class=\"hljs-string\">&quot;a&amp;b&quot;</span>\n"
        + "<span class=\"hljs-comment\">// end</span>"
    let lines = HighlightEngine.parse(markup)
    t.equal(lines.count, 2, "two lines")
    t.equal(lines[0].first?.text, "let")
    t.equal(lines[0].first?.scope, "keyword")
    t.equal(lines[0].map(\.text).joined(), "let x = \"a&b\"", "entities decoded")
    t.equal(lines[1].first?.scope, "comment")
}

t.test("the highlight.js scopes reduce to the five theme colours") {
    t.equal(HighlightEngine.paletteIndex(for: "keyword"), 0)
    t.equal(HighlightEngine.paletteIndex(for: "comment"), 1)
    t.equal(HighlightEngine.paletteIndex(for: "string"), 2)
    t.equal(HighlightEngine.paletteIndex(for: "number"), 3)
    t.equal(HighlightEngine.paletteIndex(for: nil), 4)
}

t.test("$$ on lines of its own is a block formula") {
    let parsed = blocks("# T\n\n$$\nE = mc^2\n$$\n\nafter")
    guard parsed.count == 3 else { return t.fail("expected 3 blocks, got \(parsed.count)") }
    guard case .math(let tex) = parsed[1] else { return t.fail("the formula is missing") }
    t.equal(tex, "E = mc^2")
    guard case .paragraph(let after) = parsed[2] else { return t.fail("the paragraph is missing") }
    t.equal(plainText(after), "after")
}

t.test("$$x$$ inside a sentence is an inline formula") {
    let parsed = blocks("The slope $$a$$ of the line.")
    guard case .paragraph(let content)? = parsed.first else { return t.fail("the paragraph is missing") }
    let formulas = content.compactMap { node -> String? in
        if case .math(let tex) = node { return tex } else { return nil }
    }
    t.equal(formulas, ["a"])
    // A price is not a formula: with no closing marker the text stays as it is.
    let price = blocks("It costs $$ and no more")
    guard case .paragraph(let plain)? = price.first else { return t.fail("the paragraph is missing") }
    t.equal(plainText(plain), "It costs $$ and no more")
}

t.test("the fence metadata gives language, line numbers and title") {
    let meta = BlockParser.fenceMetadata("swift, [.line-numbers: true], [.title: Location.swift]")
    t.equal(meta.language, "swift")
    t.isTrue(meta.lineNumbers, "line numbers on")
    t.equal(meta.title, "Location.swift")

    let bare = BlockParser.fenceMetadata("objectivec")
    t.equal(bare.language, "objectivec")
    t.isFalse(bare.lineNumbers, "no command, no numbers")
    t.isTrue(bare.title == nil, "no command, no title")

    t.isFalse(BlockParser.fenceMetadata("ruby, [.line-numbers: false]").lineNumbers,
              "false turns it off")
}

t.test("code-background reads box, window and plain") {
    t.equal(CodeFrameStyle(declaration: "box(github-dark)"), .box("github-dark"))
    t.equal(CodeFrameStyle(declaration: "window(nord)"), .window("nord"))
    t.equal(CodeFrameStyle(declaration: "plain"), .plain)
    t.isTrue(CodeFrameStyle(declaration: "#ff0000") == nil, "a colour is not a frame")
    t.isTrue(CodeFrameStyle(declaration: "box()") == nil, "the theme name is required")
    t.isTrue(CodeFrameStyle(declaration: "window(nord)")?.isWindow ?? false, "window has the bar")
    t.isFalse(CodeFrameStyle(declaration: "box(nord)")?.isWindow ?? true, "box does not")

    let deck = parse("code-background: window(github-dark)\n\n# T")
    t.equal(deck.slides[0].options.codeFrame, .window("github-dark"))
}

t.test("without the engines the deck still renders, with a warning") {
    let deck = parse("# T\n\n$$\nE = mc^2\n$$")
    let warnings = DeckPerfect.engineWarnings(for: deck)
    if MathEngine.shared.isAvailable {
        t.isTrue(warnings.isEmpty, "with the engine, no warning")
    } else {
        t.isTrue(warnings.contains { $0.message.contains("mathjax") },
                 "without the engine the warning names the missing file")
    }
}

t.test("MathJax sets a formula, when the engine is there") {
    guard MathEngine.shared.isAvailable else {
        return print("    (skipped: the MathJax engine is unavailable)")
    }
    guard let image = MathEngine.shared.image(for: "E = mc^2", display: true) else {
        return t.fail("no SVG")
    }
    t.isTrue(image.viewBox.width > 0, "the viewBox has a width")
    t.equal(image.declaredWidth?.unit, .ex, "MathJax measures in ex")
    // The declared ratio must match the one of the viewBox: this is the check
    // that unmasks a squashed formula.
    let declared = (image.declaredWidth?.value ?? 0) / (image.declaredHeight?.value ?? 1)
    t.close(declared, image.aspectRatio, 0.05, "consistent ratio")
}

t.test("highlight.js highlights, when the engine is there") {
    guard HighlightEngine.shared.isAvailable else {
        return print("    (skipped: the highlight.js engine is unavailable)")
    }
    t.isTrue(HighlightEngine.shared.knows("rust"), "it knows rust")
    t.isTrue(HighlightEngine.shared.knows("terraform"), "it knows terraform")
    t.isFalse(HighlightEngine.shared.knows("made-up-language"), "and it makes nothing up")
    guard let lines = HighlightEngine.shared.spans(
        in: ["/* a comment", "   over two lines */", "let x = 1;"], language: "rust") else {
        return t.fail("no spans")
    }
    t.equal(lines.count, 3, "three lines")
    // A comment over two lines is only recognised by looking at the whole block.
    t.equal(lines[1].first?.scope, "comment", "the comment carries on to the second line")
    t.equal(lines[2].first?.scope, "keyword")
}

t.test("a ```mermaid fence becomes a diagram, not code") {
    let parsed = blocks("# T\n\n```mermaid, [.description: Cash flow]\ngraph LR\n  A --> B\n```")
    guard parsed.count == 2 else { return t.fail("expected 2 blocks, got \(parsed.count)") }
    guard case .mermaid(let graph) = parsed[1] else { return t.fail("not a diagram") }
    t.equal(graph.definition, "graph LR\n  A --> B")
    t.equal(graph.description, "Cash flow")

    // An ordinary fence stays code.
    guard case .code? = blocks("```swift\nlet x = 1\n```").first else {
        return t.fail("a swift fence must stay code")
    }
}

t.test("[.graph:] reads colours and dark-mode") {
    let full = GraphOptions(declaration: "#ffffff, #aaffff, #000000, dark-mode(false)")
    t.equal(full.colors.count, 3)
    t.close(Double(full.colors[0].red), 1, 0.001)
    t.close(Double(full.colors[2].blue), 0, 0.001)
    t.equal(full.darkMode, false)

    t.equal(GraphOptions(declaration: "#123456").colors.count, 1)
    t.equal(GraphOptions(declaration: "dark-mode(true)").darkMode, true)
    t.isTrue(GraphOptions(declaration: "").isEmpty, "with no values there is nothing to apply")
    // More than three colours: the first three count.
    t.equal(GraphOptions(declaration: "#111, #222, #333, #444").colors.count, 3)

    let deck = parse("# T\n\n[.graph: #ff0000, dark-mode(false)]\n\ntext")
    t.equal(deck.slides[0].options.graph?.darkMode, false)
    t.close(Double(deck.slides[0].options.graph?.colors.first?.red ?? 0), 1, 0.001)
}

t.test("[.graph:] picks the stroke and the typeface") {
    t.equal(GraphOptions(declaration: "look(hand-drawn)").look, .handDrawn)
    t.equal(GraphOptions(declaration: "look(excalidraw)").look, .handDrawn)
    t.equal(GraphOptions(declaration: "look(classic)").look, .classic)
    // The stroke may also be named without `look(...)`.
    t.equal(GraphOptions(declaration: "excalidraw").look, .handDrawn)
    t.isTrue(GraphOptions(declaration: "look(madeup)").look == nil, "unknown stroke")
    t.equal(GraphOptions(declaration: "font(Chalkboard SE)").fontFamily, "Chalkboard SE")

    let mixed = GraphOptions(declaration: "#ff0000, look(sketch), font(Marker Felt)")
    t.equal(mixed.colors.count, 1)
    t.equal(mixed.look, .handDrawn)
    t.equal(mixed.fontFamily, "Marker Felt")

    let deck = parse("# T\n\n[.graph: look(excalidraw)]\n\ntext")
    t.equal(deck.slides[0].options.graph?.look, .handDrawn)
}

t.test("the sketched stroke is stable and brings a handwritten typeface") {
    // In rough.js a zero seed means «no seed»: without a seed of our own the
    // same diagram would come out different at every render.
    let seed = MermaidEngine.seed(for: "flowchart LR\n A --> B")
    t.equal(seed, MermaidEngine.seed(for: "flowchart LR\n A --> B"))
    t.isTrue(seed > 0, "the seed cannot be zero")
    t.isFalse(seed == MermaidEngine.seed(for: "flowchart LR\n A --> C"),
              "different definitions, different seeds")

    // With the classic stroke the typeface stays the one of the slide.
    t.equal(MermaidEngine.labelFont(look: nil, requested: nil, fallback: "Helvetica"),
            "Helvetica")
    // An explicit request always wins.
    t.equal(MermaidEngine.labelFont(look: .handDrawn, requested: "Papyrus", fallback: "Helvetica"),
            "Papyrus")
    // With the sketched stroke a handwriting is looked for: if none is
    // installed, it goes back to the typeface of the slide.
    let handwritten = MermaidEngine.labelFont(look: .handDrawn, requested: nil,
                                              fallback: "Helvetica")
    if let handwritten, handwritten != "Helvetica" {
        t.isTrue(MermaidEngine.handwritingFonts.contains(handwritten),
                 "«\(handwritten)» is not among the expected handwritings")
    }
}

t.test("colours blend and are written in hexadecimal") {
    let black = ColorValue(red: 0, green: 0, blue: 0)
    let white = ColorValue(red: 1, green: 1, blue: 1)
    t.equal(black.hexString, "#000000")
    t.equal(white.hexString, "#FFFFFF")
    t.equal(black.blended(with: white, amount: 0.5).hexString, "#808080")
    t.equal(black.blended(with: white, amount: 0).hexString, "#000000")
    t.equal(ColorValue(red: 0.4, green: 0.87, blue: 0.66).hexString, "#66DEA8")
}

t.test("mermaid composes a vector diagram, when the engine is there") {
    guard MermaidEngine.shared.isAvailable else {
        return print("    (skipped: the mermaid engine is unavailable)")
    }
    guard let diagram = MermaidEngine.shared.diagram(
        for: "graph LR\n  A[Start] --> B[End]",
        options: GraphOptions(),
        background: ColorValue(red: 0.08, green: 0.09, blue: 0.11),
        textColor: ColorValue(red: 0.95, green: 0.95, blue: 0.95),
        fontFamily: "Helvetica") else {
        return t.fail("no diagram: \(MermaidEngine.shared.lastError ?? "?")")
    }
    t.isTrue(diagram.size.width > 1 && diagram.size.height > 1, "it has a size")
    guard let provider = CGDataProvider(data: diagram.pdf as CFData),
          let document = CGPDFDocument(provider) else {
        return t.fail("the result is not a PDF")
    }
    t.equal(document.numberOfPages, 1, "a single page")
    // Vector, not rasterised: the stream must hold drawing operators, not a
    // single embedded image.
    t.isTrue(diagram.pdf.count > 1000, "the page has content")
}

t.test("a broken mermaid definition does not stop the render") {
    guard MermaidEngine.shared.isAvailable else {
        return print("    (skipped: the mermaid engine is unavailable)")
    }
    let diagram = MermaidEngine.shared.diagram(
        for: "graph TD\n  A --> ((( broken",
        options: GraphOptions(),
        background: ColorValue(red: 1, green: 1, blue: 1),
        textColor: ColorValue(red: 0, green: 0, blue: 0),
        fontFamily: nil)
    t.isTrue(diagram == nil, "no diagram")
    t.isTrue(MermaidEngine.shared.lastError?.isEmpty == false, "the error is reported")
}

t.test("a plot fence becomes a chart, with its aliases") {
    let parsed = blocks("# T\n\n```plot, [.desc: Sales]\n{\"marks\":[]}\n```")
    guard case .plot(let graph)? = parsed.last else { return t.fail("not a chart") }
    t.equal(graph.definition, "{\"marks\":[]}")
    t.equal(graph.description, "Sales")

    t.equal(BlockParser.diagramEngine("plot"), .plot)
    t.equal(BlockParser.diagramEngine("chart"), .plot)
    t.equal(BlockParser.diagramEngine("MERMAID"), .mermaid)
    t.isTrue(BlockParser.diagramEngine("swift") == nil, "swift stays code")
    t.isTrue(BlockParser.diagramEngine(nil) == nil, "a bare fence stays code")

    let deck = parse("# T\n\n[.plot-graph: #ff0000]\n\ntext")
    t.close(Double(deck.slides[0].options.plotGraph?.colors.first?.red ?? 0), 1, 0.001)
}

t.test("CSV is read with quotes, numbers and multi-line fields") {
    guard let rows = PlotEngine.parseCSV("month,sales,note\njan,120,\"a, b\"\nfeb,185,\"over\ntwo lines\"\n")
    else { return t.fail("CSV not parsed") }
    t.equal(rows.count, 2)
    t.equal(rows[0]["month"] as? String, "jan")
    // Numbers must stay numbers: Plot picks the scale from the type.
    t.close(rows[0]["sales"] as? Double ?? 0, 120, 0.001)
    t.equal(rows[0]["note"] as? String, "a, b", "a comma between quotes does not separate")
    t.equal(rows[1]["note"] as? String, "over\ntwo lines", "a field may break a line")
    t.isTrue(PlotEngine.parseCSV("") == nil, "an empty CSV is not a CSV")
}

t.test("references to external data are resolved on disk") {
    let csv = tmp.appendingPathComponent("deckperfect-data-\(UUID().uuidString).csv")
    defer { try? FileManager.default.removeItem(at: csv) }
    try "x,y\na,1\nb,2\n".write(to: csv, atomically: true, encoding: .utf8)

    let spec = "{\"marks\":[{\"type\":\"barY\",\"data\":\"\(csv.lastPathComponent)\","
        + "\"options\":{\"x\":\"x\",\"y\":\"y\"}}]}"
    let resolved = try PlotEngine.resolvingData(in: spec, baseURL: tmp)
    guard let root = resolved as? [String: Any],
          let marks = root["marks"] as? [[String: Any]],
          let rows = marks.first?["data"] as? [[String: Any]] else {
        return t.fail("the data was not substituted")
    }
    t.equal(rows.count, 2)
    t.close(rows[1]["y"] as? Double ?? 0, 2, 0.001)

    // A wrong extension and a missing file must say what happened.
    for bad in ["data.txt", "nonexistent.csv"] {
        do {
            _ = try PlotEngine.resolvingData(
                in: "{\"marks\":[{\"type\":\"barY\",\"data\":\"\(bad)\"}]}", baseURL: tmp)
            t.fail("«\(bad)» should have failed")
        } catch let error as PlotEngine.PlotError {
            t.isTrue(error.message.contains(bad), "the error names the file")
        }
    }
    do {
        _ = try PlotEngine.resolvingData(in: "{non json}", baseURL: tmp)
        t.fail("broken JSON should have failed")
    } catch {}
}

t.test("the x axis keeps the order of the data, unless a domain is explicit") {
    let spec: [String: Any] = ["marks": [[
        "type": "lineY",
        "data": [["m": "jan", "v": 1], ["m": "feb", "v": 2], ["m": "mar", "v": 3]],
        "options": ["x": "m", "y": "v"],
    ]]]
    guard let out = PlotEngine.preservingSourceOrder(spec) as? [String: Any],
          let axis = out["x"] as? [String: Any],
          let domain = axis["domain"] as? [String] else {
        return t.fail("no domain was applied")
    }
    t.equal(domain, ["jan", "feb", "mar"], "the order is the one written")

    // When the domain is already there, the rule steps aside.
    var explicit = spec
    explicit["x"] = ["domain": ["mar", "jan"]]
    guard let kept = PlotEngine.preservingSourceOrder(explicit) as? [String: Any],
          let axis2 = kept["x"] as? [String: Any],
          let domain2 = axis2["domain"] as? [String] else {
        return t.fail("the explicit domain is gone")
    }
    t.equal(domain2, ["mar", "jan"])

    // On a numeric axis nothing is touched.
    let numeric: [String: Any] = ["marks": [[
        "type": "dot", "data": [["m": 1, "v": 1]], "options": ["x": "m", "y": "v"],
    ]]]
    t.isTrue((PlotEngine.preservingSourceOrder(numeric) as? [String: Any])?["x"] == nil,
             "a numeric axis is left alone")
}

t.test("Observable Plot composes a vector chart, when the engine is there") {
    guard PlotEngine.shared.isAvailable else {
        return print("    (skipped: the Observable Plot engine is unavailable)")
    }
    let spec = """
    {"width":600,"height":300,"marks":[
      {"type":"barY","data":[{"x":"a","y":3},{"x":"b","y":7}],
       "options":{"x":"x","y":"y"}}]}
    """
    guard let drawing = PlotEngine.shared.drawing(
        for: spec, options: GraphOptions(),
        background: ColorValue(red: 1, green: 1, blue: 1),
        textColor: ColorValue(red: 0, green: 0, blue: 0),
        fontFamily: "Helvetica", baseURL: tmp) else {
        return t.fail("no chart: \(PlotEngine.shared.lastError ?? "?")")
    }
    t.isTrue(drawing.size.width > 1 && drawing.size.height > 1, "it has a size")
    guard let provider = CGDataProvider(data: drawing.pdf as CFData),
          let document = CGPDFDocument(provider) else {
        return t.fail("the result is not a PDF")
    }
    t.equal(document.numberOfPages, 1, "a single page")

    // A mark Plot does not know is reported, not ignored.
    let broken = PlotEngine.shared.drawing(
        for: "{\"marks\":[{\"type\":\"madeup\",\"data\":[1]}]}",
        options: GraphOptions(),
        background: ColorValue(red: 1, green: 1, blue: 1),
        textColor: ColorValue(red: 0, green: 0, blue: 0),
        fontFamily: nil, baseURL: tmp)
    t.isTrue(broken == nil, "no chart")
    t.isTrue(PlotEngine.shared.lastError?.contains("madeup") ?? false,
             "the error names the mark")
}

t.section("Build step")

t.test("without build-lists the slide has a single step") {
    let slide = parse("# T\n\n- a\n- b").slides[0]
    t.equal(slide.buildStepCount, 1)
}

t.test("with build-lists every item is a step and the first shows none") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n- b\n- c").slides[0]
    t.equal(slide.buildStepCount, 4)
    func hidden(_ step: Int) -> [Bool] {
        guard case .list(let list)? = slide.atBuildStep(step).foreground
            .first(where: { if case .list = $0 { return true }; return false })
        else { return [] }
        return list.items.map(\.isHidden)
    }
    t.equal(hidden(0), [true, true, true])
    t.equal(hidden(1), [false, true, true])
    t.equal(hidden(3), [false, false, false])
}

t.test("nested items have steps of their own") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n  - a1\n- b").slides[0]
    t.equal(slide.buildStepCount, 4)
}

t.test("two lists are consumed in document order") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n\ntext\n\n- b").slides[0]
    t.equal(slide.buildStepCount, 3)
}

t.test("[.build-lists: false] turns the build off on a single slide") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n[.build-lists: false]\n\n# Two\n\n- c\n- d")
    t.equal(deck.slides[0].buildStepCount, 3)
    t.equal(deck.slides[1].buildStepCount, 1)
}

t.test("a slide with nothing to build has a single step") {
    let slide = parse("build-lists: true\n\n# Header only").slides[0]
    t.equal(slide.buildStepCount, 1)
    t.equal(slide.atBuildStep(5).foreground.count, slide.foreground.count)
}

t.test("hidden items do not change the layout") {
    let source = "build-lists: true\n\n# T\n\n- alpha\n- beta\n- gamma"
    let full = try laidOut(source)
    let first = try laidOut(source, buildStep: 0)
    t.equal(first.content.count, full.content.count)
    t.close(Double(first.content.last!.origin.y), Double(full.content.last!.origin.y), 0.01,
            "same position for the list node")
    t.close(Double(first.appliedScale), Double(full.appliedScale), 0.0001, "same scale")
}

t.test("an inline formula in a hidden item is not drawn") {
    guard MathEngine.shared.isAvailable else {
        return print("    (skipped: the MathJax engine is unavailable)")
    }
    let source = "build-lists: true\n\n# T\n\n- $$x^2$$"
    func opaquePixels(step: Int) throws -> Int {
        let result = try laidOut(source, buildStep: step)
        guard let placed = result.content.last else { return -1 }
        let w = 600, h = 400
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return -1 }
        placed.node.draw(in: ctx, topLeft: CGPoint(x: 20, y: 20), canvasHeight: CGFloat(h))
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        return (0..<(w * h)).filter { bytes[$0 * 4 + 3] != 0 }.count
    }
    t.isTrue(try opaquePixels(step: 1) > 0, "visible at step 1")
    t.equal(try opaquePixels(step: 0), 0)
}

t.section("Code highlight bound to the block")

t.test("the highlight directives bind to the block that follows") {
    let slide = parse("# T\n\n[.code-highlight: 1]\n[.code-highlight: 2-3]\n```swift\na\nb\nc\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightSteps, [[1], [2, 3]])
    t.equal(code.highlightedLines, [2, 3], "the static state is the last step")
}

t.test("two code blocks keep their own sequences") {
    let source = "# T\n\n[.code-highlight: 1]\n```swift\na\n```\n\n[.code-highlight: 2]\n[.code-highlight: 3]\n```swift\nx\ny\nz\n```"
    let blocks = parse(source).slides[0].foreground.compactMap { block -> CodeBlock? in
        if case .code(let c) = block { return c }; return nil
    }
    t.equal(blocks.count, 2)
    t.equal(blocks[0].highlightSteps, [[1]])
    t.equal(blocks[1].highlightSteps, [[2], [3]])
}

t.test("all and none are steps with no dimmed lines") {
    let slide = parse("# T\n\n[.code-highlight: 1]\n[.code-highlight: all]\n```swift\na\nb\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightSteps.count, 2)
    t.equal(code.highlightSteps[1], [])
}

t.test("a directive that precedes no code applies to the whole slide, as before") {
    let slide = parse("[.code-highlight: 2]\n\n# T\n\n```swift\na\nb\n```").slides[0]
    guard case .code(let code)? = slide.foreground.first(where: { if case .code = $0 { return true }; return false })
    else { return t.fail("no code block") }
    t.equal(code.highlightedLines, [2])
}

t.test("the code steps are chained after the list ones") {
    let slide = parse("build-lists: true\n\n# T\n\n- a\n- b\n\n[.code-highlight: 1]\n[.code-highlight: 2]\n```swift\nx\ny\n```").slides[0]
    t.equal(slide.buildStepCount, 4)
    func lines(_ step: Int) -> Set<Int> {
        for block in slide.atBuildStep(step).foreground {
            if case .code(let c) = block { return c.highlightedLines }
        }
        return []
    }
    t.equal(lines(2), [1], "once the items are done, the code is at its first step")
    t.equal(lines(3), [2])
}

t.test("without build-lists the code steps still count, and they clamp") {
    let slide = parse("# T\n\n[.code-highlight: 1]\n[.code-highlight: 2]\n[.code-highlight: 1-2]\n```swift\nx\ny\n```").slides[0]
    t.equal(slide.buildStepCount, 3)
    t.equal(slide.atBuildStep(9).foreground.compactMap { b -> Set<Int>? in
        if case .code(let c) = b { return c.highlightedLines }; return nil }, [[1, 2]])
}

t.test("a directive next to text or a list stays out of the text and binds to the code") {
    for lead in ["Text", "- item"] {
        let slide = parse("# T\n\n\(lead)\n[.code-highlight: 2]\n```swift\na\nb\n```").slides[0]
        var text = ""
        var steps: [Set<Int>] = []
        for block in slide.foreground {
            switch block {
            case .paragraph(let nodes): text += String(describing: nodes)
            case .list(let list): text += String(describing: list)
            case .code(let c): steps = c.highlightSteps
            default: break
            }
        }
        t.isTrue(!text.contains("\u{1}") && !text.contains("code-highlight"), "marker in the text (\(lead))")
        t.equal(steps, [[2]])
    }
}

t.test("a directive also applies to the second code block of the slide") {
    let slide = parse("# T\n\n[.code-highlight: 2]\n```swift\none\ntwo\nthree\n```\n\n```swift\nalpha\nbeta\ngamma\n```").slides[0]
    let codeBlocks = slide.foreground.compactMap { block -> CodeBlock? in
        if case .code(let c) = block { return c }; return nil
    }
    t.equal(codeBlocks.count, 2)
    t.equal(codeBlocks[0].highlightSteps, [[2]], "the sequence of the first block does not change")
    t.equal(codeBlocks[0].highlightedLines, [2])
    t.equal(codeBlocks[1].highlightSteps, [], "the second block has no sequence of its own")
    t.equal(codeBlocks[1].highlightedLines, [2], "but it inherits the directive, as before")
}

t.test("a slide holding only a directive produces no slide") {
    let deck = parse("# One\n\n---\n\n[.code-highlight: 1]\n\n---\n\n# Three")
    t.equal(deck.slides.count, 2)
}

t.test("a directive before a diagram does not bind to the code that follows") {
    let slide = parse("# T\n\n[.code-highlight: 2]\n```mermaid\ngraph TD;\nA-->B;\n```\n\n```swift\nalpha\nbeta\n```").slides[0]
    let codeBlocks = slide.foreground.compactMap { block -> CodeBlock? in
        if case .code(let c) = block { return c }; return nil
    }
    t.equal(codeBlocks.count, 1)
    t.equal(codeBlocks[0].highlightSteps, [], "no step sequence")
    t.equal(slide.buildStepCount, 1)
    t.equal(codeBlocks[0].highlightedLines, [2], "it stays a slide directive, as before")
}

t.test("the internal fitting centres and leaves the bars") {
    let rect = SlideRasterizer.fittedRect(content: CGSize(width: 16, height: 9),
                                          in: CGSize(width: 16, height: 10))
    t.close(Double(rect.height), 9, 0.001, "height fitted")
    t.close(Double(rect.origin.y), 0.5, 0.001, "centred vertically")
    let wide = SlideRasterizer.fittedRect(content: CGSize(width: 16, height: 9),
                                          in: CGSize(width: 20, height: 9))
    t.close(Double(wide.width), 16, 0.001, "width fitted")
    t.close(Double(wide.origin.x), 2, 0.001, "centred horizontally")
}

t.test("rasterising returns an image of the requested size") {
    let deck = parse("# One\n\n---\n\n# Two")
    let raster = SlideRasterizer(deck: deck,
                                 resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                 images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    guard let image = raster.image(slideIndex: 1, step: 0, pixelSize: CGSize(width: 640, height: 360))
    else { return t.fail("no image") }
    t.equal(image.width, 640)
    t.equal(image.height, 360)
}

t.test("the bitmap cache has a cap even inside a single slide") {
    let items = (1...20).map { "- item \($0)" }.joined(separator: "\n")
    let deck = parse("build-lists: true\n\n# T\n\n\(items)")
    let raster = SlideRasterizer(deck: deck,
                                 resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                 images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    for step in 0..<deck.slides[0].buildStepCount {
        _ = raster.image(slideIndex: 0, step: step, pixelSize: CGSize(width: 160, height: 90))
    }
    t.isTrue(deck.slides[0].buildStepCount > 10, "the slide has many steps")
    t.isTrue(raster.cachedRasterCount <= 8,
             "bitmaps cached: \(raster.cachedRasterCount)")
}

t.test("the rasterised bitmap is not empty: text leaves pixels unlike the background") {
    // Counts the pixels that differ from the corner one (the background).
    func inkPixels(_ image: CGImage) -> Int {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        let bpp = image.bitsPerPixel / 8
        let first = Array(UnsafeBufferPointer(start: bytes, count: bpp))
        var count = 0
        for row in 0..<image.height {
            for col in 0..<image.width {
                let p = bytes + row * image.bytesPerRow + col * bpp
                if (0..<bpp).contains(where: { p[$0] != first[$0] }) { count += 1 }
            }
        }
        return count
    }
    let theme = try BuiltInThemes.theme(named: "plain")
    let size = CGSize(width: 640, height: 360)
    let full = SlideRasterizer(deck: parse("# A very visible title\n\nText"),
                               resolver: StylesheetResolver(theme: theme),
                               images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    guard let image = full.image(slideIndex: 0, step: 0, pixelSize: size)
    else { return t.fail("no image") }
    t.isTrue(inkPixels(image) > 100, "the slide with text has drawn pixels")
    let empty = SlideRasterizer(deck: parse("<br>"),
                                resolver: StylesheetResolver(theme: theme),
                                images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    if let blank = empty.image(slideIndex: 0, step: 0, pixelSize: size) {
        t.isTrue(inkPixels(blank) < inkPixels(image), "an empty slide has fewer drawn pixels")
    }
}

t.test("dropRaster frees the slides outside the window without losing the layout") {
    let deck = parse("# One\n\n---\n\n# Two\n\n---\n\n# Three")
    let raster = SlideRasterizer(deck: deck,
                                 resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                 images: ImageLoader(baseURL: tmp), forceAutoscale: false)
    _ = raster.image(slideIndex: 0, step: 0, pixelSize: CGSize(width: 320, height: 180))
    raster.dropRaster(outside: 2...2)
    t.isTrue(raster.image(slideIndex: 0, step: 0, pixelSize: CGSize(width: 320, height: 180)) != nil,
             "it is regenerated on demand")
}

t.section("Presentation")

t.test("the model refuses an empty deck") {
    t.isTrue(PresentationModel(deck: parse("")) == nil, "no slides, no model")
}

t.test("forward exhausts the steps and then changes slide") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    _ = model.handle(.forward); _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 2))
    _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 1, step: 0))
}

t.test("backward re-enters the previous slide at its last step") {
    let deck = parse("build-lists: true\n\n# One\n\n- a\n- b\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    for _ in 0..<3 { _ = model.handle(.forward) }
    _ = model.handle(.backward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 2))
}

t.test("at the ends the navigation does not leave the deck") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    _ = model.handle(.backward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    _ = model.handle(.forward)
    t.equal(model.position, PresentationPosition(slide: 0, step: 0))
    t.isTrue(model.nextSlideIndex == nil, "the last slide has no next one")
}

t.test("the blackout toggles off and does not move the position") {
    guard let model = PresentationModel(deck: parse("# One\n\n---\n\n# Two")) else {
        return t.fail("no model")
    }
    _ = model.handle(.black)
    t.isTrue(model.isBlacked, "blackout on")
    _ = model.handle(.black)
    t.isFalse(model.isBlacked, "blackout off")
    _ = model.handle(.black)
    _ = model.handle(.forward)
    t.isFalse(model.isBlacked, "a navigation key clears the blackout")
    t.equal(model.position, PresentationPosition(slide: 0, step: 0), "without moving")
}

t.test("quit closes") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    t.isFalse(model.handle(.quit), "handle returns false")
}

t.test("a slide without notes has an empty note list") {
    guard let model = PresentationModel(deck: parse("# One")) else { return t.fail("no model") }
    t.isTrue(model.presenterNotes.isEmpty, "no notes")
}

t.section("Watch")

t.test("a reloaded deck keeps the position, the clock and the blackout") {
    guard let model = PresentationModel(deck: parse("# One\n\n---\n\n# Two\n\n---\n\n# Three")) else {
        return t.fail("no model")
    }
    model.go(to: PresentationPosition(slide: 1, step: 0))
    _ = model.handle(.black)
    let before = model.elapsed
    t.isTrue(model.replaceDeck(parse("# One\n\n---\n\n# Two, edited\n\n---\n\n# Three\n\n---\n\n# Four")),
             "a deck with slides is accepted")
    t.equal(model.position, PresentationPosition(slide: 1, step: 0))
    t.isTrue(model.isBlacked, "the blackout stays")
    t.isTrue(model.elapsed >= before, "the clock does not restart")
    t.isTrue(model.nextSlideIndex == 2, "the navigation follows the new deck")
}

t.test("a reloaded deck that is shorter moves the position to its last slide") {
    guard let model = PresentationModel(deck: parse("# One\n\n---\n\n# Two\n\n---\n\n# Three")) else {
        return t.fail("no model")
    }
    model.go(to: PresentationPosition(slide: 2, step: 0))
    model.replaceDeck(parse("# One\n\n---\n\n# Two"))
    t.equal(model.position, PresentationPosition(slide: 1, step: 0))
}

t.test("a reloaded deck with no slides is refused and changes nothing") {
    guard let model = PresentationModel(deck: parse("# One\n\n---\n\n# Two")) else { return t.fail("no model") }
    model.go(to: PresentationPosition(slide: 1, step: 0))
    t.isFalse(model.replaceDeck(parse("")), "an empty deck is refused")
    t.equal(model.position, PresentationPosition(slide: 1, step: 0))
    t.isTrue(model.nextSlideIndex == nil, "still the old deck")
}

t.test("the sources of a deck: the Markdown first, then the datasets of its charts") {
    let base = URL(fileURLWithPath: "/decks")
    let markdown = base.appendingPathComponent("talk.md")
    let deck = DeckParser().parse("# One\n\n---\n\n```plot\n{\"dataFile\": \"sales.csv\", \"marks\": []}\n```",
                                  baseURL: base)
    let files = DeckSources.files(markdown: markdown, deck: deck)
    t.equal(files.map(\.lastPathComponent), ["talk.md", "sales.csv"])
    t.equal(DeckSources.files(markdown: markdown, deck: nil).map(\.lastPathComponent), ["talk.md"])
}

t.test("the deck watcher calls back on a change and follows a growing list of files") {
    let md = URL(fileURLWithPath: "/decks/talk.md")
    let csv = URL(fileURLWithPath: "/decks/sales.csv")
    var disk: [URL: DatasetSignature] = [md: DatasetSignature(exists: true, size: 10)]
    var list = [md]
    var queued: [() -> Void] = []
    var calls: [[URL: DatasetChange]] = []
    let watcher = DeckWatcher(files: { list }, state: { disk[$0] ?? .missing },
                              schedule: { _, work in queued.append(work) }) { calls.append($0) }
    watcher.start()
    defer { watcher.stop() }
    func settle() { while !queued.isEmpty { queued.removeFirst()() } }

    // The Markdown is saved and now reads a dataset.
    disk[md] = DatasetSignature(exists: true, size: 20)
    disk[csv] = DatasetSignature(exists: true, size: 5)
    list = [md, csv]
    watcher.poke(); settle()
    t.equal(calls.count, 1)
    t.equal(calls.first?[md], .modified)
    t.equal(watcher.watched, [md, csv], "the new dataset is watched")

    // Only the dataset changes.
    disk[csv] = DatasetSignature(exists: true, size: 6)
    watcher.poke(); settle()
    t.equal(calls.count, 2)
    t.equal(calls.last?[csv], .modified)

    // Nothing changes: no call.
    watcher.poke(); settle()
    t.equal(calls.count, 2)
}

t.test("the deck watcher hears a real atomic save of the Markdown") {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("deckperfect-watch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let md = directory.appendingPathComponent("talk.md")
    try "# One\n".write(to: md, atomically: false, encoding: .utf8)
    var heard = 0
    let watcher = DeckWatcher(files: { [md] }, debounce: 0.05) { _ in heard += 1 }
    watcher.start()
    defer { watcher.stop() }
    try "# One\n\n---\n\n# Two\n".write(to: md, atomically: true, encoding: .utf8)
    let deadline = Date().addingTimeInterval(5)
    while heard == 0, Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    t.equal(heard, 1)
}

t.section("Choosing the displays")

let builtIn = DisplayInfo(index: 0, name: "Built-in", pixelSize: CGSize(width: 2560, height: 1600), isMain: true)
let projector = DisplayInfo(index: 1, name: "Projector", pixelSize: CGSize(width: 1920, height: 1080), isMain: false)

t.test("a single display: no notes, no questions") {
    let choice = try DisplayChoice.resolve(displays: [builtIn], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in t.fail("it must not ask"); return nil })
    t.equal(choice, DisplaySelection(projector: 0, notes: nil))
}

t.test("the flags beat the menu") {
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 2, notesFlag: 1,
                                           interactive: true, ask: { _ in t.fail("it must not ask"); return nil })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
}

t.test("with no flags and no interactive terminal it chooses by itself") {
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: false, ask: { _ in nil })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0), "projection on the non-main display")
}

t.test("an index out of range is an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 7, notesFlag: nil,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .indexOutOfRange(7) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("projection and notes on the same display are an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 1, notesFlag: 1,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .sameDisplay(0) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("the interactive menu reads two answers") {
    var answers = ["2", "1"]
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
}

t.test("the menu lists the displays with 1-based indices") {
    let text = DisplayChoice.menu(for: [builtIn, projector])
    t.isTrue(text.contains("1)") && text.contains("2)"), "1-based indices")
    t.isTrue(text.contains("Projector"), "the name of the display")
}

t.test("a non-numeric answer is asked again, then accepted") {
    var answers = ["x", "2", "1"]
    var questions = 0
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in questions += 1; return answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
    t.equal(questions, 3, "one extra question for the typo")
}

t.test("three non-numeric answers throw invalidAnswer with the typed text") {
    var questions = 0
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                      interactive: true, ask: { _ in questions += 1; return "2a" })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .invalidAnswer("2a") = error {} else { t.fail("wrong error: \(error)") }
        t.equal(questions, 3, "three attempts")
    }
}

t.test("an empty or absent answer accepts the default") {
    var answers: [String?] = ["", nil]
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
}

t.test("a single flag in interactive mode: only the other display is asked for") {
    var questions: [String] = []
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 1, notesFlag: nil,
                                           interactive: true, ask: { questions.append($0); return "2" })
    t.equal(choice, DisplaySelection(projector: 0, notes: 1))
    t.equal(questions.count, 1, "a single question")
}

t.test("a single flag with no terminal: the default avoids the display already taken") {
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: 2,
                                           interactive: false, ask: { _ in nil })
    t.equal(choice, DisplaySelection(projector: 0, notes: 1), "the default (non-main) is taken by the notes")
    let other = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: 1, notesFlag: nil,
                                          interactive: false, ask: { _ in nil })
    t.equal(other, DisplaySelection(projector: 0, notes: 1), "the notes cannot fall back on the main display")
}

t.test("the same display chosen twice at the prompt is asked again, then accepted") {
    var answers = ["2", "2", "1"]
    var questions: [String] = []
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true,
                                           ask: { questions.append($0); return answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
    t.equal(questions.count, 3, "one extra question for the typo")
    t.isTrue(questions[2].contains("both sit on display 2"), "the reason for the refusal precedes the question")
}

t.test("the same display three times at the prompt throws sameDisplay") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                      interactive: true, ask: { _ in "2" })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .sameDisplay(1) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("a refused answer is explained before being asked again") {
    var answers = ["x", "9", "2", "1"]
    var questions: [String] = []
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true,
                                           ask: { questions.append($0); return answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
    t.isTrue(questions[1].hasPrefix("«x» is not a display number\n"), "the refusal is explained")
    t.isTrue(questions[2].hasPrefix("Display 9 does not exist\n"), "the index is explained")
}

t.test("the menu only shows up in the first question") {
    var questions: [String] = []
    _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                  interactive: true, ask: { questions.append($0); return "" })
    t.equal(questions.count, 2)
    t.isTrue(questions[0].contains("Projector"), "the menu is in the first")
    t.isFalse(questions[1].contains("Projector"), "no menu in the second")
}

t.test("no display at all is an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [], projectorFlag: nil, notesFlag: nil,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .noDisplays = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("with a single display an out-of-range flag is still an error") {
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn], projectorFlag: 7, notesFlag: nil,
                                      interactive: false, ask: { _ in nil })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .indexOutOfRange(7) = error {} else { t.fail("wrong error: \(error)") }
    }
}

t.test("the error messages use 1-based indices") {
    t.equal(DisplayChoiceError.noDisplays.description, "No display available")
    t.equal(DisplayChoiceError.indexOutOfRange(7).description, "Display 7 does not exist")
    t.equal(DisplayChoiceError.invalidAnswer("x").description, "«x» is not a display number")
    t.equal(DisplayChoiceError.sameDisplay(0).description,
            "Projection and notes cannot both sit on display 1")
}

t.test("a number out of range at the prompt is asked again, then accepted") {
    var answers = ["9", "2", "1"]
    var questions = 0
    let choice = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                           interactive: true, ask: { _ in questions += 1; return answers.removeFirst() })
    t.equal(choice, DisplaySelection(projector: 1, notes: 0))
    t.equal(questions, 3, "one extra question for the mistake")
}

t.test("three numbers out of range throw indexOutOfRange with the last one typed") {
    var answers = ["5", "0", "9"]
    var questions = 0
    do {
        _ = try DisplayChoice.resolve(displays: [builtIn, projector], projectorFlag: nil, notesFlag: nil,
                                      interactive: true, ask: { _ in questions += 1; return answers.removeFirst() })
        t.fail("it should have thrown")
    } catch let error as DisplayChoiceError {
        if case .indexOutOfRange(9) = error {} else { t.fail("wrong error: \(error)") }
        t.equal(questions, 3, "three attempts")
    }
}


t.section("Transitions")

func transition(_ declaration: String) -> SlideTransition {
    SlideTransition.parse(declaration).transition
}

t.test("a bare name gives the transition with the default duration") {
    let parsed = SlideTransition.parse("fade")
    t.equal(parsed.transition.kind, .fade)
    t.close(parsed.transition.duration, SlideTransition.defaultDuration, 0.0001)
    t.isTrue(parsed.warning == nil, "no warning")
}

t.test("the number in parentheses is the duration in seconds") {
    t.close(transition("fade(0.5)").duration, 0.5, 0.0001)
}

t.test("horizontal and vertical give the default direction of each axis") {
    t.equal(transition("push(horizontal)").direction, .rightToLeft)
    t.equal(transition("push(vertical)").direction, .bottomToTop)
}

t.test("direction and duration live together in the parentheses, in any order") {
    let a = transition("push(vertical, 0.6)")
    t.equal(a.kind, .push)
    t.equal(a.direction, .bottomToTop)
    t.close(a.duration, 0.6, 0.0001)
    let b = transition("reveal(0.2, lefttoright)")
    t.equal(b.kind, .reveal)
    t.equal(b.direction, .leftToRight)
    t.close(b.duration, 0.2, 0.0001)
}

t.test("fadeThroughColor takes the colour in parentheses, black without one") {
    t.equal(transition("fadeThroughColor(#ff0000)").color,
            ColorValue(red: 1, green: 0, blue: 0))
    t.equal(transition("fadeThroughColor").color, ColorValue(red: 0, green: 0, blue: 0))
}

t.test("a true boolean means fade, a false one means no transition") {
    t.equal(transition("true").kind, .fade)
    t.equal(transition("").kind, .fade)
    t.equal(transition("false").kind, .none)
    t.equal(transition("none").kind, .none)
}

t.test("the unimplemented transitions become fade, with a warning") {
    for name in ["move", "wipe", "wipeFromCenter", "barnDoor", "flip", "iris", "spotlight"] {
        let parsed = SlideTransition.parse(name)
        t.equal(parsed.transition.kind, .fade, name)
        t.isTrue(parsed.warning != nil, "\(name) must be reported")
    }
}

t.test("a value that is not a transition turns none on, with a warning") {
    let parsed = SlideTransition.parse("whatever")
    t.equal(parsed.transition.kind, .none)
    t.isTrue(parsed.warning != nil, "it must be reported")
}

t.test("doorway, cube, crossZoom and dots are recognised with their duration") {
    t.equal(transition("doorway(0.8)").kind, .doorway)
    t.close(transition("doorway(0.8)").duration, 0.8, 0.0001)
    t.equal(transition("cube(0.8)").kind, .cube)
    t.equal(transition("crossZoom(0.7)").kind, .crossZoom)
    t.equal(transition("CROSSZOOM").kind, .crossZoom)
    t.equal(transition("dots(0.7)").kind, .dots)
    t.isTrue(SlideTransition.parse("cube(0.8)").warning == nil, "no warning")
}

t.test("only the four new transitions are forward-only") {
    for name in ["doorway", "cube", "crossZoom", "dots"] {
        t.isTrue(transition(name).forwardOnly, name)
    }
    for name in ["fade", "zoom", "push", "reveal", "fadeThroughColor"] {
        t.isFalse(transition(name).forwardOnly, name)
    }
}

t.test("a zero or negative duration on the new transitions is reported and replaced") {
    for text in ["doorway(0)", "dots(-1)"] {
        let parsed = SlideTransition.parse(text)
        t.close(parsed.transition.duration, SlideTransition.defaultDuration, 0.0001)
        t.isTrue(parsed.warning != nil, "\(text) must be reported")
    }
}

t.test("going back reverses the direction, and two reversals return to the start") {
    let forward = transition("push(rightToLeft)")
    t.equal(forward.effectiveDirection, .rightToLeft)
    t.equal(forward.reversed.effectiveDirection, .leftToRight)
    t.equal(forward.reversed.reversed.effectiveDirection, .rightToLeft)
    t.isTrue(forward.reversed.isBackward, "the reversed one is marked as backward")
}

t.test("the document directive applies to every slide") {
    let deck = parse("slide-transition: zoom\n\n# One\n\n---\n\n# Two")
    t.equal(deck.slides[0].options.slideTransition?.kind, .zoom)
    t.equal(deck.slides[1].options.slideTransition?.kind, .zoom)
    t.isTrue(deck.warnings.isEmpty, "no warnings")
}

t.test("a slide directive beats the document one, and only there") {
    let deck = parse("slide-transition: fade\n\n# One\n\n---\n\n[.slide-transition: push]\n\n# Two")
    t.equal(deck.slides[0].options.slideTransition?.kind, .fade)
    t.equal(deck.slides[1].options.slideTransition?.kind, .push)
}

t.test("an unimplemented transition in the document produces a warning") {
    let deck = parse("slide-transition: iris\n\n# One")
    t.equal(deck.slides[0].options.slideTransition?.kind, .fade)
    t.equal(deck.presentationWarnings.count, 1)
}

t.test("the transition warnings do not dirty the PDF nor trip --strict") {
    let deck = parse("slide-transition: iris\n\n# One\n\n---\n\n[.slide-transition: whatever]\n\n# Two")
    t.isTrue(deck.warnings.isEmpty, "the PDF path knows nothing about them")
    t.equal(deck.presentationWarnings.count, 2, "only --present sees them")
}

t.test("between the steps of one slide there is no transition") {
    let deck = parse("slide-transition: fade\nbuild-lists: true\n\n# One\n\n- a\n- b")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let before = model.position
    _ = model.handle(.forward)
    t.equal(model.transition(from: before, fallback: .none).kind, .none)
}

t.test("forward plays the transition of the arriving slide") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: zoom]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let before = model.position
    _ = model.handle(.forward)
    let played = model.transition(from: before, fallback: .none)
    t.equal(played.kind, .zoom)
    t.isFalse(played.isBackward, "going forward it is not reversed")
}

t.test("backward plays the transition of the slide being left, reversed") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: push(horizontal)]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    _ = model.handle(.forward)
    let before = model.position
    _ = model.handle(.backward)
    let played = model.transition(from: before, fallback: .none)
    t.equal(played.kind, .push)
    t.isTrue(played.isBackward, "reversed")
    t.equal(played.effectiveDirection, .leftToRight)
}

t.test("a forward-only transition plays advancing by one slide") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: cube(0.8)]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let before = model.position
    _ = model.handle(.forward)
    t.equal(model.transition(from: before, fallback: .none).kind, .cube)
}

t.test("going back over a forward-only transition changes slide without effect") {
    let deck = parse("# One\n\n---\n\n[.slide-transition: cube(0.8)]\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    _ = model.handle(.forward)
    let before = model.position
    _ = model.handle(.backward)
    t.equal(model.transition(from: before, fallback: .none).kind, .none)
}

t.test("the forward-only rule holds for the command-line fallback too") {
    let deck = parse("# One\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let fallback = SlideTransition.parse("doorway(0.8)").transition
    let start = model.position
    _ = model.handle(.forward)
    t.equal(model.transition(from: start, fallback: fallback).kind, .doorway)
    let second = model.position
    _ = model.handle(.backward)
    t.equal(model.transition(from: second, fallback: fallback).kind, .none)
}

t.test("with no directive the command-line fallback transition applies") {
    let deck = parse("# One\n\n---\n\n# Two")
    guard let model = PresentationModel(deck: deck) else { return t.fail("no model") }
    let before = model.position
    _ = model.handle(.forward)
    let fallback = SlideTransition.parse("fade(0.4)").transition
    let played = model.transition(from: before, fallback: fallback)
    t.equal(played.kind, .fade)
    t.close(played.duration, 0.4, 0.0001)
}

t.test("a transition of zero duration is not played") {
    t.isFalse(transition("fade(0)").isAnimated, "zero duration, no animation")
    t.isFalse(transition("none").isAnimated, "none does not animate")
    t.isTrue(transition("fade").isAnimated, "fade animates")
}

t.test("the incoming slide starts from the side the direction brings it in from") {
    t.equal(transition("push(righttoleft)").incomingOffset, CGVector(dx: 1, dy: 0))
    t.equal(transition("push(lefttoright)").incomingOffset, CGVector(dx: -1, dy: 0))
    t.equal(transition("push(bottomtotop)").incomingOffset, CGVector(dx: 0, dy: -1))
    t.equal(transition("push(toptobottom)").incomingOffset, CGVector(dx: 0, dy: 1))
}

t.test("going back the incoming slide arrives from the opposite side") {
    t.equal(transition("push(righttoleft)").reversed.incomingOffset, CGVector(dx: -1, dy: 0))
}

t.test("the outgoing slide leaves on the side opposite to where the new one enters") {
    let forward = transition("push(righttoleft)")
    t.equal(forward.outgoingOffset, CGVector(dx: -1, dy: 0))
    t.equal(forward.reversed.outgoingOffset, CGVector(dx: 1, dy: 0))
}

t.test("zoom grows going forward and shrinks going back") {
    t.isTrue(transition("zoom").zoomStartScale < 1, "going forward the slide arrives smaller")
    t.isTrue(transition("zoom").reversed.zoomStartScale > 1, "going back it arrives larger")
}

t.test("only push and reveal slide; fade, zoom and fadeThroughColor do not") {
    t.isTrue(transition("push").slides, "push slides")
    t.isTrue(transition("reveal").slides, "reveal slides")
    t.isFalse(transition("fade").slides, "fade does not slide")
    t.isFalse(transition("zoom").slides, "zoom does not slide")
    t.isFalse(transition("fadeThroughColor").slides, "fadeThroughColor does not slide")
}

t.test("in reveal the incoming slide stays still under the one leaving") {
    t.equal(transition("reveal(righttoleft)").incomingOffset, CGVector(dx: 0, dy: 0))
    t.equal(transition("reveal(righttoleft)").outgoingOffset, CGVector(dx: -1, dy: 0))
}

t.section("Projection view")

func bitmap(_ width: Int, _ height: Int, gray: CGFloat) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// The three layers of the view, in the order `ProjectorView` adds them.
func layers(_ view: ProjectorView) -> (slide: CALayer, incoming: CALayer, color: CALayer)? {
    guard let sublayers = view.layer?.sublayers, sublayers.count == 3 else { return nil }
    return (sublayers[0], sublayers[1], sublayers[2])
}

func projectorView() -> ProjectorView {
    ProjectorView(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080))
}

let firstBitmap = bitmap(1600, 900, gray: 0.2)
let secondBitmap = bitmap(1600, 900, gray: 0.8)

t.test("without a transition the bitmap goes on the slide layer and the others stay hidden") {
    let view = projectorView()
    view.show(firstBitmap)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isTrue((l.slide.contents as! CGImage?) === firstBitmap, "the slide is on its layer")
    t.isTrue(l.incoming.isHidden, "the incoming layer is hidden")
    t.isTrue(l.color.isHidden, "the veil is hidden")
}

t.test("the bitmap sits in the fitted rectangle, with the bars outside") {
    let view = projectorView()
    view.show(firstBitmap)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    // 1600x900 is 16:9 like the test screen: no bars, it fills everything.
    t.close(Double(l.slide.frame.width), 1920, 0.5)
    t.close(Double(l.slide.frame.height), 1080, 0.5)
}

t.test("during the transition the new slide is on the incoming layer and the old one below") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(secondBitmap, transition: SlideTransition.parse("push").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isFalse(l.incoming.isHidden, "the incoming layer is visible")
    t.isTrue((l.incoming.contents as! CGImage?) === secondBitmap, "with the new slide")
    t.isTrue((l.slide.contents as! CGImage?) === firstBitmap, "the old one is still below")
    t.isTrue(l.incoming.animation(forKey: "position") != nil, "and it is moving")
}

t.test("advancing during a transition closes it and restarts from the new slide") {
    let view = projectorView()
    let third = bitmap(1600, 900, gray: 0.5)
    view.show(firstBitmap)
    view.show(secondBitmap, transition: SlideTransition.parse("push(2)").transition)
    view.show(third, transition: SlideTransition.parse("push(2)").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isTrue((l.slide.contents as! CGImage?) === secondBitmap,
             "the interrupted transition reached its destination")
    t.isTrue((l.incoming.contents as! CGImage?) === third, "and the third one is coming in")
    t.close(Double(l.slide.frame.width), 1920, 0.5, "without leaving the layer displaced")
}

t.test("the blackout does not animate and leaves nothing on screen") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(nil, transition: SlideTransition.parse("fade").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isTrue(l.slide.contents == nil, "nothing on the slide layer")
    t.isTrue(l.incoming.isHidden, "nothing on the incoming layer")
    t.isTrue(view.image == nil, "the view knows it is blacked out")
}

t.test("fadeThroughColor raises a veil of the requested colour over the whole projection") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(secondBitmap, transition: SlideTransition.parse("fadeThroughColor(#ff0000)").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isFalse(l.color.isHidden, "the veil is visible")
    t.equal(l.color.frame, CGRect(x: 0, y: 0, width: 1920, height: 1080), "it covers everything")
    t.close(Double(l.color.backgroundColor?.components?[0] ?? 0), 1, 0.01, "red")
}

t.test("when the bitmap changes size nothing animates: the geometry is no longer the same") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(bitmap(800, 450, gray: 0.9), transition: SlideTransition.parse("push").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isTrue(l.incoming.isHidden, "no animation")
}

t.test("cube and doorway play on effect layers of their own") {
    for name in ["cube", "doorway"] {
        let view = projectorView()
        view.show(firstBitmap)
        view.show(secondBitmap, transition: SlideTransition.parse("\(name)(0.8)").transition)
        t.isTrue((view.layer?.sublayers?.count ?? 0) > 3, "\(name): effect layers during the effect")
    }
}

t.test("dots reveals the new slide through a mask of dots") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(secondBitmap, transition: SlideTransition.parse("dots(0.7)").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isFalse(l.incoming.isHidden, "the new slide is on the incoming layer")
    t.isTrue(l.incoming.mask != nil, "seen through a mask")
}

t.test("crossZoom blurs both slides while they dissolve") {
    let view = projectorView()
    view.show(firstBitmap)
    view.show(secondBitmap, transition: SlideTransition.parse("crossZoom(0.7)").transition)
    guard let l = layers(view) else { return t.fail("three layers expected") }
    t.isFalse((l.slide.filters ?? []).isEmpty, "the old slide is blurred")
    t.isFalse((l.incoming.filters ?? []).isEmpty, "the new slide is blurred")
    t.isTrue(l.incoming.animation(forKey: "opacity") != nil, "and it fades in")
}

t.test("an effect overtaken by the next slide leaves only the three base layers") {
    for name in ["cube", "doorway", "dots", "crossZoom"] {
        let view = projectorView()
        view.show(firstBitmap)
        view.show(secondBitmap, transition: SlideTransition.parse("\(name)(0.8)").transition)
        view.show(bitmap(1600, 900, gray: 0.5))
        t.equal(view.layer?.sublayers?.count, 3, name)
        t.isTrue(view.layer?.sublayers?.allSatisfy { $0.mask == nil && ($0.filters ?? []).isEmpty } ?? false,
                 "\(name): no mask nor filter left behind")
        guard let l = layers(view) else { return t.fail("three layers expected") }
        t.isFalse(l.slide.isHidden, "\(name): the slide layer is visible again")
    }
}

runYAMLFrontmatterTests(t)
runQRCodesTests(t)
runThemesTests(t)
runPowerPointImportTests(t)
runPlotChartsTests(t)
runMCPServerTests(t)
runThemePickerTests(t)

exit(t.summary())
