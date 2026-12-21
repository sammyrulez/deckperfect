import Foundation
import CoreGraphics
import ImageIO
import AppKit
import DeckPerfect

/// The visual theme selector: where the theme directive lives, how it is
/// rewritten, which slides are sampled, and the previews.
func runThemePickerTests(_ t: TestRunner) {
    t.section("Theme picker — preamble")

    func deck(_ source: String) -> SlideDeck {
        DeckParser().parse(source, baseURL: URL(fileURLWithPath: "/tmp"))
    }

    t.test("preamble plain") {
        let p = deck("theme: Dark, 2\nfooter: x\n\n# T").preamble
        t.equal(p.plainThemeLines, [0])
        t.equal(p.yamlThemeLines, [])
        t.equal(p.end, 3)
    }

    t.test("preamble yaml") {
        let p = deck("---\ntitle: a\ntheme: Folio\n---\n\n# T").preamble
        t.equal(p.yamlThemeLines, [2])
        t.equal(p.plainThemeLines, [])
        t.equal(p.frontmatter, 0...3)
    }

    t.test("preamble both") {
        let p = deck("---\ntheme: Ink\n---\ntheme: Dark\n\n# T").preamble
        t.equal(p.yamlThemeLines, [1])
        t.equal(p.plainThemeLines, [3])
    }

    t.test("preamble none") {
        t.equal(deck("# T").preamble, DeckPreamble())
    }

    t.section("Theme picker — directive writer")

    func rewrite(_ source: String, _ name: String = "Folio", _ variant: Int = 3) -> String? {
        try? ThemeDirectiveWriter.rewrite(source, name: name, variant: variant).source
    }

    func failure(_ source: String) -> String? {
        do {
            _ = try ThemeDirectiveWriter.rewrite(source, name: "Folio", variant: 3)
            return nil
        } catch let error as ThemeDirectiveWriter.Failure {
            return error.code
        } catch {
            return "\(error)"
        }
    }

    t.test("replaces plain") {
        t.equal(rewrite("theme: Dark, 2\n\n# T\n"), "theme: Folio, 3\n\n# T\n")
        t.equal(try ThemeDirectiveWriter.rewrite("theme: Dark\n\n# T", name: "Folio", variant: 3).location,
                .replacedPlain)
    }

    t.test("replaces yaml") {
        t.equal(rewrite("---\ntags: [a]\ntheme: Dark\n---\n\n# T\n"),
                "---\ntags: [a]\ntheme: Folio, 3\n---\n\n# T\n")
    }

    t.test("yaml keeps quotes, key spelling and comment") {
        t.equal(rewrite("---\ntheme: \"Dark, 2\"\n---\n\n# T\n"), "---\ntheme: \"Folio, 3\"\n---\n\n# T\n")
        t.equal(rewrite("---\ntheme: 'Dark, 2'\n---\n\n# T\n"), "---\ntheme: 'Folio, 3'\n---\n\n# T\n")
        t.equal(rewrite("---\nTheme: Ink\n---\n\n# T\n"), "---\nTheme: Folio, 3\n---\n\n# T\n")
        t.equal(rewrite("---\ntheme: Ink # mine\n---\n\n# T\n"), "---\ntheme: Folio, 3 # mine\n---\n\n# T\n")
        t.equal(rewrite("---\nTHEME:   \"Ink\"   # keep me\n---\n\n# T\n"),
                "---\nTHEME:   \"Folio, 3\"   # keep me\n---\n\n# T\n")
        t.equal(rewrite("---\ntheme: \"Ink # not a comment\"\n---\n\n# T\n"), "---\ntheme: \"Folio, 3\"\n---\n\n# T\n")
        t.equal(rewrite("---\ntheme: \"Ink\"\r\n---\r\n\r\n# T\r\n".replacingOccurrences(of: "---\ntheme", with: "---\r\ntheme")),
                "---\r\ntheme: \"Folio, 3\"\r\n---\r\n\r\n# T\r\n")
    }

    t.test("yaml quoting escapes the name") {
        t.equal(rewrite("---\ntheme: 'Ink'\n---\n\n# T\n", "It's", 1), "---\ntheme: 'It''s, 1'\n---\n\n# T\n")
        t.equal(rewrite("---\ntheme: \"Ink\"\n---\n\n# T\n", "Say \"hi\"", 1),
                "---\ntheme: \"Say \\\"hi\\\", 1\"\n---\n\n# T\n")
    }

    t.test("plain keeps key spelling") {
        t.equal(rewrite("Theme: Dark\n\n# T\n"), "Theme: Folio, 3\n\n# T\n")
    }

    t.test("plain wins and duplicates go") {
        t.equal(rewrite("---\ntheme: Ink\n---\ntheme: Dark\ntheme: Plain, 2\n\n# T\n"),
                "theme: Folio, 3\n\n# T\n", "an emptied frontmatter goes")
        t.equal(rewrite("---\ntags: [a]\ntheme: Ink\n---\ntheme: Dark\ntheme: Plain, 2\n\n# T\n"),
                "---\ntags: [a]\n---\ntheme: Folio, 3\n\n# T\n")
    }

    t.test("inserts into frontmatter") {
        t.equal(rewrite("---\naliases: [x]\n---\n\n# T\n"),
                "---\naliases: [x]\ntheme: Folio, 3\n---\n\n# T\n")
    }

    t.test("inserts at top with blank line") {
        let result = rewrite("# T\n\nbody\n")
        t.equal(result, "theme: Folio, 3\n\n# T\n\nbody\n")
        t.equal(deck(result ?? "").slides.count, 1)
    }

    t.test("inserts above other metadata") {
        t.equal(rewrite("footer: x\n\n# T\n"), "theme: Folio, 3\nfooter: x\n\n# T\n")
    }

    t.test("keeps CRLF") {
        t.equal(rewrite("theme: Dark\r\n\r\n# T\r\n"), "theme: Folio, 3\r\n\r\n# T\r\n")
        t.equal(rewrite("# T\r\n"), "theme: Folio, 3\r\n\r\n# T\r\n")
    }

    t.test("keeps missing final newline") {
        t.equal(rewrite("theme: Dark\n\n# T"), "theme: Folio, 3\n\n# T")
    }

    t.test("leaves code and slides alone") {
        t.equal(rewrite("# T\n\n```\ntheme: Dark\n```\n"), "theme: Folio, 3\n\n# T\n\n```\ntheme: Dark\n```\n")
    }

    t.test("commented directive") {
        t.equal(failure("theme: Dark <!-- old -->\n\n# T"), "COMMENTED_DIRECTIVE")
    }

    t.test("always writes variant 1") {
        t.equal(rewrite("# T", "Folio", 1), "theme: Folio, 1\n\n# T")
    }

    t.test("unusual line breaks are refused") {
        t.equal(failure("footer: x\rslidenumbers: true\rtheme: Dark\n\n# Title\n\nbody\n"), "UNUSUAL_LINE_BREAKS")
        t.equal(failure("footer: x\r\r\ntheme: Dark\r\r\n\r\r\n# Title\r\r\n"), "UNUSUAL_LINE_BREAKS")
        t.equal(rewrite("# T\n\nline\u{2028}break\n"), "theme: Folio, 3\n\n# T\n\nline\u{2028}break\n",
                "a break inside a slide does not matter")
    }

    t.test("verification sees slide text turned into metadata") {
        t.equal(failure("<!-- c -->\ntitle: hello\n\n# T\n"), "VERIFICATION_FAILED")
        t.equal(failure("\nautoscale: true\n\n# T"), "VERIFICATION_FAILED")
    }

    t.test("invalid name") {
        t.equal((try? ThemeDirectiveWriter.rewrite("# T", name: "Talk, dark", variant: 1)) == nil, true)
    }

    t.section("Theme picker — samples and previews")

    t.test("samples default") {
        let d = deck("# Title\n\n---\n\n# Points\n\n- a\n- b\n\n---\n\n```swift\nlet x = 1\n```\n\n---\n\n```\ny\n```")
        t.equal(ThemeSampleSlides.pick(d), [0, 1, 2])
    }

    t.test("samples skip what is missing") {
        t.equal(ThemeSampleSlides.pick(deck("# A\n\n---\n\n# B\n\n---\n\n# C")), [0])
        t.equal(ThemeSampleSlides.pick(deck("# A\n\n---\n\n# B\n\n---\n\n![inline](x.png)")), [0, 2])
    }

    t.test("one-slide deck") {
        t.equal(ThemeSampleSlides.pick(deck("# Only\n\ntext")), [0])
        t.equal(ThemeSampleSlides.pick(deck("")), [])
    }

    t.test("bundled choices") {
        let choices = ThemeChoice.bundled()
        t.equal(choices.map(\.id), BuiltInThemes.names)
        t.equal(choices.map(\.directiveName), ["Plain", "Dark", "Ink", "Zodiak", "Folio", "Signal", "Rally"])
        t.equal(choices[4].label(variant: 3), "Folio 3")
    }

    t.test("preview ignores the deck theme") {
        let d = deck("theme: Dark\n\n# Hello")
        let renderer = ThemePreviewRenderer(deck: d, images: ImageLoader(baseURL: URL(fileURLWithPath: "/tmp")))
        let plain = ThemeChoice.bundled()[0]
        guard let image = renderer.image(plain, variantIndex: 0, slideIndex: 0, pixelWidth: 160) else {
            return t.fail("no image")
        }
        t.equal(image.width, 160)
        t.equal(image.height, 90)
        // The corner pixel is the theme's background, not Dark's.
        let background = plain.document.variants[0].backgroundColor
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 1 - image.height, width: image.width, height: image.height))
        t.close(Double(pixel[0]) / 255, Double(background.red), 0.02, "red")
        t.close(Double(pixel[1]) / 255, Double(background.green), 0.02, "green")
        t.isTrue(renderer.warnings(plain, variantIndex: 0).isEmpty, "no warnings on a short slide")
    }

    t.test("warnings are per combination and not repeated") {
        let items = (1...40).map { "- item \($0)" }.joined(separator: "\n")
        let d = deck("autoscale: false\n\n# Long\n\n\(items)")
        let renderer = ThemePreviewRenderer(deck: d, images: ImageLoader(baseURL: URL(fileURLWithPath: "/tmp")))
        let zodiak = ThemeChoice.bundled().first { $0.id == "zodiak" }!
        for width in [160, 320, 333] {
            _ = renderer.image(zodiak, variantIndex: 0, slideIndex: 0, pixelWidth: width)
        }
        _ = renderer.image(zodiak, variantIndex: 1, slideIndex: 0, pixelWidth: 160)
        let first = renderer.warnings(zodiak, variantIndex: 0)
        t.equal(first.filter { $0.contains("overflows") }.count, 1, "one overflow note")
        t.equal(Set(first).count, first.count, "no duplicates")
        t.equal(first.filter { $0.hasPrefix("font") }, renderer.warnings(zodiak, variantIndex: 1).filter { $0.hasPrefix("font") },
                "the same missing fonts are reported for both variants")
    }

    t.section("Theme picker — command line")

    t.test("picker options") {
        let options = try ThemePickerOptions.parse(["talk.md", "--choose-theme", "--preview-slides", "2,5",
                                                    "-a", "4:3", "--substitute-font", "A=B", "--no-open-fonts"])
        t.equal(options.input.lastPathComponent, "talk.md")
        t.equal(options.slideNumbers, [2, 5])
        t.equal(options.aspectRatio, .fourByThree)
        t.equal(options.fontSubstitutions, ["A": "B"])
        t.isFalse(options.usesOpenFontCatalog)
        t.equal(try ThemePickerOptions.parse(["--choose-theme", "x.md"]).slideNumbers, nil)
    }

    t.test("picker options reject") {
        for arguments in [["talk.md", "--choose-theme", "--notes"],
                          ["talk.md", "--choose-theme", "--preview-slides", "0"],
                          ["talk.md", "--choose-theme", "--preview-slides", "1,2,3,4"],
                          ["talk.md", "--choose-theme", "--preview-slides", "a"],
                          ["talk.md", "--choose-theme", "-a", "1:1"],
                          ["--choose-theme"],
                          ["a.md", "b.md", "--choose-theme"]] {
            t.isTrue((try? ThemePickerOptions.parse(arguments)) == nil, "\(arguments) is refused")
        }
    }

    t.test("grid selection moves with the arrows") {
        var selection = ThemeGridSelection(rowLengths: [2, 4, 3], row: 0, column: 1)
        selection.move(.right)
        t.equal(selection.column, 1, "the end of a row stops")
        selection.move(.down)
        t.equal([selection.row, selection.column], [1, 1])
        selection.move(.right); selection.move(.right)
        t.equal(selection.column, 3)
        selection.move(.down)
        t.equal([selection.row, selection.column], [2, 2], "a shorter row clamps the column")
        selection.move(.down)
        t.equal(selection.row, 2, "the last row stops")
        selection.move(.up); selection.move(.up); selection.move(.up)
        t.equal(selection.row, 0)
        selection.move(.left); selection.move(.left); selection.move(.left)
        t.equal(selection.column, 0)
    }

    t.test("⌘Q and ⌘W leave the picker without changes") {
        final class Target: NSObject {
            var cancels = 0
            @objc func cancelPressed() { cancels += 1 }
        }
        let target = Target()
        let menu = ThemePickerApp.mainMenu(cancelTarget: target, cancelAction: #selector(Target.cancelPressed))
        let items = menu.items.flatMap { $0.submenu?.items ?? [] }
        for key in ["q", "w"] {
            guard let item = items.first(where: { $0.keyEquivalent == key }) else {
                t.fail("no menu item for ⌘\(key.uppercased())"); continue
            }
            t.equal(item.keyEquivalentModifierMask, .command)
            t.isTrue(item.target === target, "⌘\(key.uppercased()) does not end the process")
            t.equal(item.action, #selector(Target.cancelPressed))
        }
    }

    t.section("Theme picker — contact sheet")

    let cell = CGSize(width: 160, height: 90)
    func cells(_ count: Int) -> [ContactCell] {
        (0..<count).map { ContactCell(image: nil, label: "Theme \($0 + 1)", highlighted: $0 == 0) }
    }

    t.test("sheet size") {
        guard let image = ThemeContactSheet.image(rows: [cells(3), cells(3)], cellSize: cell) else {
            return t.fail("no image")
        }
        t.isTrue(image.width >= 3 * 160, "width holds three cells")
        t.isTrue(CGFloat(image.height) >= 2 * ThemeContactSheet.rowHeight(cellSize: cell) - 1, "height holds two rows")
    }

    t.test("ragged rows") {
        let wide = ThemeContactSheet.image(rows: [cells(4), cells(3)], cellSize: cell)
        let narrow = ThemeContactSheet.image(rows: [cells(3), cells(3)], cellSize: cell)
        t.isTrue((wide?.width ?? 0) > (narrow?.width ?? 0), "the longest row sets the width")
    }

    t.test("rows per page") {
        let big = CGSize(width: 320, height: 180)
        let rows = ThemeContactSheet.rowsPerPage(cellSize: big)
        t.isTrue(rows >= 1, "at least one row")
        guard let image = ThemeContactSheet.image(rows: Array(repeating: cells(2), count: rows), cellSize: big) else {
            return t.fail("no image")
        }
        t.isTrue(image.height <= ThemeContactSheet.maxSide, "a full page fits in maxSide")
    }

    t.test("png round-trip") {
        guard let image = ThemeContactSheet.image(rows: [cells(2)], cellSize: cell),
              let data = ThemeContactSheet.png(image),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let back = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return t.fail("no PNG") }
        t.equal(back.width, image.width)
        t.equal(back.height, image.height)
    }

    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("deckperfect-picker-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    t.test("refuses on revision mismatch") {
        let url = directory.appendingPathComponent("a.md")
        try "theme: Dark\n\n# T\n".write(to: url, atomically: true, encoding: .utf8)
        do {
            _ = try ThemeDirectiveWriter.write(to: url, name: "Folio", variant: 3, expectedRevision: "deadbeef")
            t.fail("expected REVISION_MISMATCH")
        } catch let error as ThemeDirectiveWriter.Failure {
            t.equal(error.code, "REVISION_MISMATCH")
        }
        t.equal(try String(contentsOf: url, encoding: .utf8), "theme: Dark\n\n# T\n")
    }

    t.test("write follows a symlink") {
        let real = directory.appendingPathComponent("real.md")
        let link = directory.appendingPathComponent("link.md")
        try "# T\n".write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        _ = try ThemeDirectiveWriter.write(to: link, name: "Folio", variant: 3, expectedRevision: nil)
        t.equal(try String(contentsOf: real, encoding: .utf8), "theme: Folio, 3\n\n# T\n")
        let type = try FileManager.default.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType
        t.equal(type, .typeSymbolicLink, "the link stays a link")
    }

    t.test("write returns new revision") {
        let url = directory.appendingPathComponent("b.md")
        try "# T\n".write(to: url, atomically: true, encoding: .utf8)
        let before = ThemeDirectiveWriter.revision(of: try Data(contentsOf: url))
        let (result, revision) = try ThemeDirectiveWriter.write(to: url, name: "Folio", variant: 3,
                                                                expectedRevision: before)
        t.equal(result.line, "theme: Folio, 3")
        t.equal(revision, ThemeDirectiveWriter.revision(of: try Data(contentsOf: url)))
        t.equal(try String(contentsOf: url, encoding: .utf8), "theme: Folio, 3\n\n# T\n")
    }
}
