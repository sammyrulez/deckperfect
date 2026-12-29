import Foundation
import DeckPerfect

/// The parts of a minimal PowerPoint file, written the way PowerPoint writes
/// them: a 16:9 slide (960 × 540 pt), one master with a title and a body
/// placeholder, a title layout, and a theme.
struct PowerPointFixture {
    /// `bgPr` content of the master background; `nil` for none.
    var background: String? = #"<a:solidFill><a:schemeClr val="bg2"/></a:solidFill>"#
    var masterPicture = false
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
        for (path, text) in parts {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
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

    t.test("a picture background and a logo are reported, not carried over") {
        var fixture = PowerPointFixture()
        fixture.background = #"<a:blipFill><a:blip r:embed="rId9"/></a:blipFill>"#
        fixture.masterPicture = true
        let url = try fixture.write(to: folder.appendingPathComponent("pictures.pptx"))
        let result = try PowerPointThemeImporter().importTheme(from: url, name: "Pictures")
        t.isTrue(result.warnings.contains { $0.contains("background is a picture") }, "\(result.warnings)")
        t.isTrue(result.warnings.contains { $0.contains("1 picture(s)") }, "\(result.warnings)")
        t.equal(result.document.variants[0].backgroundColor.hexString.uppercased(), "#FFFFFF", "falls back on bg1")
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
