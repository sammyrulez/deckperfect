import Foundation
import CoreGraphics
import ImageIO
import CoreText
import DeckPerfect

/// The parts of a minimal PowerPoint file, written the way PowerPoint writes
/// them: a 16:9 slide (960 × 540 pt), one master with a title and a body
/// placeholder, a title layout, and a theme.
struct PowerPointFixture {
    /// `bgPr` content of the master background; `nil` for none.
    var background: String? = #"<a:solidFill><a:schemeClr val="bg2"/></a:solidFill>"#
    var masterPicture = false
    /// Binary parts (pictures), by archive path; the master's `rId9` points at
    /// `ppt/media/image1.png`.
    var media: [String: Data] = [:]
    var bodyPlaceholderSize: Int? = 2400

    var parts: [String: String] {
        let ns = #"xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" "#
            + #"xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" "#
            + #"xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main""#
        let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let bodyList = bodyPlaceholderSize.map {
            #"<a:lstStyle><a:lvl1pPr><a:defRPr sz="\#($0)"/></a:lvl1pPr></a:lstStyle>"#
        } ?? "<a:lstStyle/>"
        let picture = masterPicture
            ? #"<p:pic><p:nvPicPr><p:cNvPr id="9" name="Logo"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr></p:pic>"#
            : ""
        return [
            "ppt/presentation.xml": """
                <p:presentation \(ns)><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
                <p:sldSz cx="12192000" cy="6858000"/></p:presentation>
                """,
            "ppt/_rels/presentation.xml.rels": """
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="\(rel)/slideMaster" Target="slideMasters/slideMaster1.xml"/>
                </Relationships>
                """,
            "ppt/slideMasters/_rels/slideMaster1.xml.rels": """
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
                <Relationship Id="rId1" Type="\(rel)/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
                <Relationship Id="rId2" Type="\(rel)/theme" Target="../theme/theme1.xml"/>
                <Relationship Id="rId9" Type="\(rel)/image" Target="../media/image1.png"/>
                </Relationships>
                """,
            "ppt/slideMasters/slideMaster1.xml": """
                <p:sldMaster \(ns)><p:cSld>
                \(background.map { "<p:bg><p:bgPr>\($0)</p:bgPr></p:bg>" } ?? "")
                <p:spTree>
                <p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
                <p:spPr><a:xfrm><a:off x="838200" y="365125"/><a:ext cx="10515600" cy="1325563"/></a:xfrm></p:spPr>
                <p:txBody><a:bodyPr/><a:lstStyle/><a:p/></p:txBody></p:sp>
                <p:sp><p:nvSpPr><p:cNvPr id="3" name="Body"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>
                <p:spPr><a:xfrm><a:off x="838200" y="1825625"/><a:ext cx="10515600" cy="4351338"/></a:xfrm></p:spPr>
                <p:txBody><a:bodyPr/>\(bodyList)<a:p/></p:txBody></p:sp>
                \(picture)
                </p:spTree></p:cSld>
                <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3"
                 accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
                <p:txStyles>
                <p:titleStyle><a:lvl1pPr algn="ctr"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc>
                <a:defRPr sz="4400" b="1" cap="all"><a:solidFill><a:schemeClr val="tx1"><a:lumMod val="75000"/>
                <a:lumOff val="25000"/></a:schemeClr></a:solidFill><a:latin typeface="+mj-lt"/></a:defRPr></a:lvl1pPr></p:titleStyle>
                <p:bodyStyle><a:lvl1pPr algn="l"><a:defRPr sz="2800"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill>
                <a:latin typeface="+mn-lt"/></a:defRPr></a:lvl1pPr></p:bodyStyle>
                </p:txStyles></p:sldMaster>
                """,
            "ppt/slideLayouts/slideLayout1.xml": """
                <p:sldLayout \(ns) type="title"><p:cSld><p:spTree>
                <p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="ctrTitle"/></p:nvPr></p:nvSpPr>
                <p:spPr/><p:txBody><a:bodyPr/><a:lstStyle><a:lvl1pPr><a:defRPr sz="6000"/></a:lvl1pPr></a:lstStyle><a:p/></p:txBody></p:sp>
                </p:spTree></p:cSld></p:sldLayout>
                """,
            "ppt/theme/theme1.xml": """
                <a:theme \(ns) name="Fixture"><a:themeElements>
                <a:clrScheme name="Fixture">
                <a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>
                <a:dk2><a:srgbClr val="0E2841"/></a:dk2><a:lt2><a:srgbClr val="E8E8E8"/></a:lt2>
                <a:accent1><a:srgbClr val="156082"/></a:accent1><a:accent2><a:srgbClr val="E97132"/></a:accent2>
                <a:accent3><a:srgbClr val="196B24"/></a:accent3><a:accent4><a:srgbClr val="0F9ED5"/></a:accent4>
                <a:accent5><a:srgbClr val="A02B93"/></a:accent5><a:accent6><a:srgbClr val="4EA72E"/></a:accent6>
                <a:hlink><a:srgbClr val="467886"/></a:hlink><a:folHlink><a:srgbClr val="96607D"/></a:folHlink>
                </a:clrScheme>
                <a:fontScheme name="Fixture"><a:majorFont><a:latin typeface="Georgia"/></a:majorFont>
                <a:minorFont><a:latin typeface="Helvetica Neue"/></a:minorFont></a:fontScheme>
                <a:fmtScheme name="Fixture"><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>
                <a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:blipFill/></a:bgFillStyleLst></a:fmtScheme>
                </a:themeElements></a:theme>
                """,
        ]
    }

    /// Writes the parts and zips them with `/usr/bin/zip` (`-0`: stored).
    func write(to url: URL, stored: Bool = false) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("deckperfect-pptx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = parts.mapValues { Data($0.utf8) }.merging(media) { text, _ in text }
        for (path, data) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: file)
        }
        try? FileManager.default.removeItem(at: url)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = folder
        zip.arguments = ["-q", "-r", stored ? "-0" : "-9", url.path, "."]
        try zip.run()
        zip.waitUntilExit()
        return url
    }
}

func runPowerPointImportTests(_ t: TestRunner) {
    t.section("PowerPoint themes")

    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("deckperfect-pptx-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    t.test("the ZIP reader reads deflated and stored entries, and refuses what is not a ZIP") {
        for stored in [false, true] {
            let url = try PowerPointFixture().write(to: folder.appendingPathComponent("zip-\(stored).pptx"),
                                                    stored: stored)
            let archive = try ZipArchive(url: url)
            let text = try archive.contents(of: "ppt/theme/theme1.xml").map { String(decoding: $0, as: UTF8.self) }
            t.isTrue(text?.contains("Helvetica Neue") == true, "theme readable (stored: \(stored))")
            t.isTrue(try archive.contents(of: "nope.xml") == nil, "a missing entry is nil")
        }
        do {
            _ = try ZipArchive(data: Data("plain text, not a zip at all".utf8))
            t.fail("a non-ZIP was accepted")
        } catch {}
    }

    t.test("colours, fonts, sizes, alignment and margins come from the master") {
        let url = try PowerPointFixture().write(to: folder.appendingPathComponent("Company Template.pptx"))
        let result = try PowerPointThemeImporter().importTheme(from: url)
        let theme = result.document
        t.equal(theme.name, "Company Template")
        t.equal(theme.identifier, "company-template")

        let base = theme.stylesheet["base"]!
        let header = base.style["header1"]!
        t.equal(header.font, "Georgia")
        t.equal(header.size, 59, "44 pt on a 960 pt slide → 1280 pt")
        t.equal(header.weight, "bold")
        t.equal(header.alignment, .center)
        t.equal(header.letterCase, .uppercase)
        t.equal(header.lineHeightMultiple, 0.9)
        t.equal(base.style["paragraph"]?.font, "Helvetica Neue")
        t.equal(base.style["paragraph"]?.size, 32, "the placeholder's 24 pt beats the master's 28")
        t.equal(base.style["paragraph"]?.alignment, .left)
        t.equal(theme.stylesheet["only-header"]?.style["header1"]?.size, 80, "the title layout's 60 pt")
        t.equal(base.contentInsets?.left, 88)
        t.equal(base.contentInsets?.right, 88)
        t.equal(base.contentInsets?.top, 38)
        t.equal(base.contentInsets?.bottom, 71)

        t.equal(theme.variants.map(\.name), ["master", "dark", "accent"])
        let master = theme.variants[0]
        t.equal(master.backgroundColor.hexString.uppercased(), "#E8E8E8", "bg2 → lt2")
        t.equal(master.roleColors["header1"]?.hexString.uppercased(), "#404040", "tx1 with lumMod/lumOff")
        t.equal(master.roleColors["paragraph"]?.hexString.uppercased(), "#000000")
        t.equal(theme.variants[1].backgroundColor.hexString.uppercased(), "#0E2841", "dark: the navy dk2")
        t.equal(theme.variants[2].backgroundColor.hexString.uppercased(), "#156082", "accent1")
        t.isTrue(result.warnings.isEmpty, "no warnings: \(result.warnings)")
    }

    t.test("every variant keeps the text legible") {
        let url = try PowerPointFixture().write(to: folder.appendingPathComponent("legible.pptx"))
        let theme = try PowerPointThemeImporter().importTheme(from: url).document
        for variant in theme.variants {
            for role in ["paragraph", "header1", "link"] {
                guard let color = variant.roleColors[role] else { t.fail("\(variant.name): no \(role)"); continue }
                t.isTrue(QRColors.contrastRatio(color, variant.backgroundColor) >= 3,
                         "\(variant.name).\(role) on its background")
            }
        }
    }

    t.test("a missing background picture and a logo are reported") {
        var fixture = PowerPointFixture()
        fixture.background = #"<a:blipFill><a:blip r:embed="rId9"/></a:blipFill>"#
        fixture.masterPicture = true
        let url = try fixture.write(to: folder.appendingPathComponent("pictures.pptx"))
        let result = try PowerPointThemeImporter().importTheme(from: url, name: "Pictures")
        t.isTrue(result.warnings.contains { $0.contains("could not be found") }, "\(result.warnings)")
        t.isTrue(result.warnings.contains { $0.contains("1 picture(s)") }, "\(result.warnings)")
        t.isTrue(result.assets.isEmpty)
        t.equal(result.document.variants[0].backgroundColor.hexString.uppercased(), "#FFFFFF", "falls back on bg1")
    }

    t.test("a gradient background becomes the master variant's backgroundGradient") {
        var fixture = PowerPointFixture()
        fixture.background = #"<a:gradFill><a:gsLst><a:gs pos="100000"><a:srgbClr val="000080"/></a:gs>"#
            + #"<a:gs pos="0"><a:srgbClr val="FFFFFF"/></a:gs></a:gsLst><a:lin ang="5400000"/></a:gradFill>"#
        let url = try fixture.write(to: folder.appendingPathComponent("gradient.pptx"))
        let result = try PowerPointThemeImporter().importTheme(from: url, name: "Gradient")
        let gradient = result.document.variants[0].backgroundGradient
        t.equal(gradient?.colors.map { $0.hexString.uppercased() }, ["#FFFFFF", "#000080"], "sorted by position")
        t.equal(gradient?.locations, [0, 1])
        t.equal(gradient?.angle, 90)
        t.equal(result.document.variants[0].backgroundColor.hexString.uppercased(), "#8080C0", "the average")
        t.isTrue(result.document.variants[1].backgroundGradient == nil, "only the master variant")
        t.isTrue(result.warnings.isEmpty, "\(result.warnings)")
    }

    t.test("a background picture is extracted and recoloured with its duotone") {
        var fixture = PowerPointFixture()
        fixture.background = #"<a:blipFill><a:blip r:embed="rId9"><a:duotone><a:srgbClr val="000080"/>"#
            + #"<a:srgbClr val="80C0FF"/></a:duotone></a:blip><a:stretch/></a:blipFill>"#
        fixture.media["ppt/media/image1.png"] = grayRamp()
        let url = try fixture.write(to: folder.appendingPathComponent("picture.pptx"))
        let result = try PowerPointThemeImporter().importTheme(from: url, name: "Picture", assetFolder: "Picture")
        t.equal(Array(result.assets.keys), ["Picture/background.png"])
        t.isTrue(result.source.contains(#""backgroundImage" : "Picture/background.png""#)
                 || result.source.contains(#""backgroundImage": "Picture/background.png""#), "relative path in the JSON")
        // The ramp's black end becomes the first duotone colour, its white end the second.
        let image = result.assets.values.first.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        t.equal(image.flatMap { pixel($0, x: 0) }?.hexString.uppercased(), "#000080")
        t.equal(image.flatMap { pixel($0, x: $0.width - 1) }?.hexString.uppercased(), "#80C0FF")
    }

    t.test("the theme renders a slide") {
        let url = try PowerPointFixture().write(to: folder.appendingPathComponent("render.pptx"))
        let theme = try PowerPointThemeImporter().importTheme(from: url).document
        let deck = DeckParser().parse("# Title\n\nSome text", baseURL: folder)
        for index in theme.variants.indices {
            let resolver = StylesheetResolver(theme: theme, variantIndex: index)
            let sheet = resolver.stylesheet(for: deck.slides[0].attributes(deck: deck.options, hasFooter: false))
            let result = SlideLayout(slide: deck.slides[0], sheet: sheet, deck: deck.options,
                                     images: ImageLoader(baseURL: folder), totalSlides: 1).layout()
            t.isFalse(result.content.isEmpty, "variant \(index + 1) lays out")
            t.equal(result.backgroundColor, theme.variants[index].backgroundColor)
        }
    }

    t.test("a theme's background picture is relative to the theme file and gives way to the slide's") {
        let themeFolder = folder.appendingPathComponent("themes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: themeFolder.appendingPathComponent("Brand"),
                                                withIntermediateDirectories: true)
        try grayRamp().write(to: themeFolder.appendingPathComponent("Brand/background.png"))
        var json = try JSON.parse(BuiltInThemes.source(named: "plain")!)
        var variants = json["variants"]!.arrayValue!
        var first = variants[0]
        var base = first["base"]!
        base.set("backgroundImage", "Brand/background.png")
        base.set("backgroundGradient", ["colors": ["#FF0000", "#0000FF"], "angle": 0])
        first.set("base", base)
        variants[0] = first
        json.set("variants", .array(variants))
        let themeFile = themeFolder.appendingPathComponent("Brand.dstheme")
        try json.pretty.write(to: themeFile, atomically: true, encoding: .utf8)
        let theme = try ThemeLoader().load(contentsOf: themeFile)
        t.equal(theme.variants[0].backgroundImage?.standardizedFileURL.path,
                themeFolder.appendingPathComponent("Brand/background.png").standardizedFileURL.path)

        func layout(_ source: String) -> SlideLayoutResult {
            let deck = DeckParser().parse(source, baseURL: folder)
            let sheet = StylesheetResolver(theme: theme)
                .stylesheet(for: deck.slides[0].attributes(deck: deck.options, hasFooter: false))
            return SlideLayout(slide: deck.slides[0], sheet: sheet, deck: deck.options,
                               images: ImageLoader(baseURL: folder), totalSlides: 1).layout()
        }
        let plainSlide = layout("# Title")
        t.equal(plainSlide.backgroundImages.count, 1, "the theme's picture")
        t.isTrue(plainSlide.backgroundImages.first?.filter == nil, "never filtered: it is the template's own")
        t.isTrue(plainSlide.backgroundGradient != nil)
        t.equal(layout("[.background-color: #222222]\n\n# Title").backgroundImages.count, 0, "a slide colour wins")
        t.isTrue(layout("[.background-color: #222222]\n\n# Title").backgroundGradient == nil)
        let photo = folder.appendingPathComponent("photo.png")
        try grayRamp().write(to: photo)
        t.equal(layout("![](photo.png)\n\n# Title").backgroundImages.count, 1, "the slide's picture replaces it")
    }

    t.test("the ZIP writer's archives read back, deflated and stored") {
        var writer = ZipWriter()
        let text = Data(String(repeating: "deckperfect theme ", count: 200).utf8)
        let noise = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 2_654_435_761 >> 7) })
        try writer.add("theme.json", text)
        try writer.add("images/noise.bin", noise)
        try writer.add("empty.txt", Data())
        t.isTrue((try? writer.add("theme.json", text)) == nil, "a duplicate path is refused")
        let archive = try ZipArchive(data: writer.finish())
        t.equal(try archive.contents(of: "theme.json"), text)
        t.equal(try archive.contents(of: "images/noise.bin"), noise)
        t.equal(try archive.contents(of: "empty.txt"), Data())
        t.equal(writer.finish(), writer.finish(), "the same content gives the same bytes")
    }

    t.test("a theme package carries its picture and loads anywhere") {
        let source = folder.appendingPathComponent("package-src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("art"),
                                                withIntermediateDirectories: true)
        try grayRamp().write(to: source.appendingPathComponent("art/back.png"))
        var json = try JSON.parse(BuiltInThemes.source(named: "plain")!)
        var variant = json["variants"]!.arrayValue![0]
        var base = variant["base"]!
        base.set("backgroundImage", "art/back.png")
        variant.set("base", base)
        json.set("variants", [variant, variant])
        let (package, warnings) = try ThemePackage.packing(source: json.pretty, baseURL: source)
        t.equal(warnings, [])
        t.equal(Array(package.files.keys), ["images/back.png"], "one copy for both variants")
        t.isTrue(package.source.contains("\"images/back.png\""))
        t.isFalse(package.source.contains("art/back.png"))

        let elsewhere = folder.appendingPathComponent("package-dst-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let file = elsewhere.appendingPathComponent("Moved.dstheme")
        try package.write(to: file)
        try FileManager.default.removeItem(at: source)
        let archive = try ZipArchive(url: file)
        t.equal(Set(archive.entries.keys), ["theme.json", "images/back.png"])
        let theme = try ThemeLoader().load(contentsOf: file)
        t.equal(theme.variants.count, 2)
        let picture = theme.variants[0].backgroundImage
        t.equal(picture.flatMap { try? Data(contentsOf: $0) }, grayRamp(), "the picture comes from the package")

        let missing = try ThemePackage.packing(source: json.pretty, baseURL: source)
        t.equal(missing.package.files.count, 0)
        t.equal(missing.warnings.count, 2, "a missing picture is reported, per variant")
    }

    t.test("a theme package keeps the fonts its stylesheet names and drops the others") {
        let fontURL = CTFontDescriptorCopyAttribute(
            CTFontDescriptorCreateWithNameAndSize("Menlo-Regular" as CFString, 12), kCTFontURLAttribute) as? URL
        guard let fontURL, let fontData = try? Data(contentsOf: fontURL) else {
            t.record("Menlo is not installed")
            return
        }
        // Plain names Menlo for code: without it, no style names Menlo.
        var json = try JSON.parse(BuiltInThemes.source(named: "plain")!.replacingOccurrences(of: "Menlo", with: "Courier"))
        let existing = ["fonts/" + fontURL.lastPathComponent: fontData]
        let unused = try ThemePackage.packing(source: json.pretty, baseURL: nil, existing: existing).package
        t.equal(unused.files.count, 0, "no style names Menlo")

        var stylesheet = json["stylesheet"]!
        var group = stylesheet["base"]!
        var styles = group["style"]!
        var code = styles["code"] ?? [:]
        code.set("font", "Menlo-Regular")
        styles.set("code", code)
        group.set("style", styles)
        stylesheet.set("base", group)
        json.set("stylesheet", stylesheet)
        let used = try ThemePackage.packing(source: json.pretty, baseURL: nil, existing: existing).package
        t.equal(Array(used.files.keys), Array(existing.keys), "kept while named")
        let fresh = try ThemePackage.packing(source: json.pretty, baseURL: nil).package
        t.equal(fresh.files.count, 0, "a macOS font is never packed")

        let file = folder.appendingPathComponent("fonts-\(UUID().uuidString).dstheme")
        try used.write(to: file)
        t.isTrue(try ThemeLoader().load(contentsOf: file).stylesheet["base"]?.style["code"]?.font == "Menlo-Regular")
    }

    t.test("a theme archive that escapes its folder is refused") {
        var writer = ZipWriter()
        try writer.add("theme.json", Data(BuiltInThemes.source(named: "plain")!.utf8))
        try writer.add("../evil.png", Data([1, 2, 3]))
        t.isTrue((try? ThemePackage(data: writer.finish())) == nil)
        var bare = ZipWriter()
        try bare.add("images/a.png", Data([1]))
        t.isTrue((try? ThemePackage(data: bare.finish())) == nil, "no theme.json")
    }

    t.test("the gradient is drawn across the slide at its angle") {
        var json = try JSON.parse(BuiltInThemes.source(named: "plain")!)
        var variant = json["variants"]!.arrayValue![0]
        var base = variant["base"]!
        base.set("backgroundGradient", ["colors": ["#FF0000", "#0000FF"], "angle": 0])
        variant.set("base", base)
        json.set("variants", [variant])
        let theme = try ThemeLoader().load(json.pretty)
        let deck = DeckParser().parse("# Title", baseURL: folder)
        let sheet = StylesheetResolver(theme: theme)
            .stylesheet(for: deck.slides[0].attributes(deck: deck.options, hasFooter: false))
        let result = SlideLayout(slide: deck.slides[0], sheet: sheet, deck: deck.options,
                                 images: ImageLoader(baseURL: folder), totalSlides: 1).layout()
        let size = result.size
        let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        SlideDrawer(images: ImageLoader(baseURL: folder), debugFrames: false)
            .draw(result, in: context, canvasSize: size)
        let image = context.makeImage()!
        let left = pixel(image, x: 1, y: image.height - 4), right = pixel(image, x: image.width - 2, y: image.height - 4)
        t.isTrue((left?.red ?? 0) > 0.9 && (left?.blue ?? 1) < 0.1, "red on the left: \(String(describing: left))")
        t.isTrue((right?.blue ?? 0) > 0.9 && (right?.red ?? 1) < 0.1, "blue on the right: \(String(describing: right))")
    }

    t.test("a file that is not a presentation is an error") {
        let url = folder.appendingPathComponent("empty.pptx")
        try "not a zip".write(to: url, atomically: true, encoding: .utf8)
        do {
            _ = try PowerPointThemeImporter().importTheme(from: url)
            t.fail("accepted a non-ZIP")
        } catch let error as PowerPointThemeImporter.ImportError {
            t.isTrue(error.description.contains("not a ZIP"), error.description)
        }
    }
}

/// A 16 × 4 PNG going from black (left) to white (right).
func grayRamp() -> Data {
    let width = 16, height = 4
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let value = UInt8(x * 255 / (width - 1))
            let index = (y * width + x) * 4
            pixels[index] = value; pixels[index + 1] = value; pixels[index + 2] = value
        }
    }
    let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

/// The colour of one pixel (row counted from the top; the middle row by default).
func pixel(_ image: CGImage, x: Int, y: Int? = nil) -> ColorValue? {
    let row = y ?? image.height / 2
    var rgba = [UInt8](repeating: 0, count: 4)
    guard let context = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: -CGFloat(x), y: -CGFloat(image.height - 1 - row), width: CGFloat(image.width),
                                   height: CGFloat(image.height)))
    return ColorValue(red: CGFloat(rgba[0]) / 255, green: CGFloat(rgba[1]) / 255, blue: CGFloat(rgba[2]) / 255)
}
