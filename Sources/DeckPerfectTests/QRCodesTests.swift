import Foundation
import AppKit
import CoreGraphics
import CoreImage
import DeckPerfect

// MARK: - Helpers (private copies: main.swift's are not touched)

private let qrTmp = URL(fileURLWithPath: "/tmp")

private func qrParse(_ source: String) -> SlideDeck {
    DeckParser().parse(source, baseURL: qrTmp)
}

private func qrLaidOut(_ source: String, theme: String = "plain") throws -> SlideLayoutResult {
    let deck = qrParse(source)
    let resolver = StylesheetResolver(theme: try BuiltInThemes.theme(named: theme))
    let slide = deck.slides[0]
    let hasFooter = !(slide.options.footerText?.isEmpty ?? true)
    let sheet = resolver.stylesheet(for: slide.attributes(deck: deck.options, hasFooter: hasFooter))
    return SlideLayout(slide: slide, sheet: sheet, deck: deck.options,
                       images: ImageLoader(baseURL: qrTmp), totalSlides: deck.slides.count).layout()
}

/// The matrix CoreImage generates for `text` at level M, quiet zone removed:
/// the oracle the from-scratch encoder is compared against.
private func coreImageMatrix(_ text: String) -> (size: Int, dark: (Int, Int) -> Bool)? {
    guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(Data(text.utf8), forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let output = filter.outputImage else { return nil }
    let context = CIContext(options: [.useSoftwareRenderer: true])
    guard let image = context.createCGImage(output, from: output.extent) else { return nil }
    let width = image.width, height = image.height
    var pixels = [UInt8](repeating: 0, count: width * height)
    guard let gray = CGContext(data: &pixels, width: width, height: height,
                               bitsPerComponent: 8, bytesPerRow: width,
                               space: CGColorSpaceCreateDeviceGray(),
                               bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    gray.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    // Find the quiet zone: the first dark pixel of the top-left finder.
    var margin = 0
    while margin < width, pixels[margin * width + margin] > 127 { margin += 1 }
    let size = width - 2 * margin
    let snapshot = pixels
    return (size, { x, y in snapshot[(y + margin) * width + (x + margin)] < 128 })
}

/// Reads the mask out of the first copy of the format information.
private func formatMask(size: Int, dark: (Int, Int) -> Bool) -> Int? {
    var bits = 0
    func put(_ i: Int, _ x: Int, _ y: Int) { if dark(x, y) { bits |= 1 << i } }
    for i in 0...5 { put(i, 8, i) }
    put(6, 8, 7); put(7, 8, 8); put(8, 7, 8)
    for i in 9..<15 { put(i, 14 - i, 8) }
    return (0..<8).first { QRCode.formatBits(mask: $0) == bits }
}

/// Draws `code` black on white, `scale` pixels per module, quiet zone of four.
private func bitmap(of code: QRCode, scale: Int = 8) -> CGImage? {
    let side = (code.size + 8) * scale
    guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
    ctx.setFillColor(gray: 0, alpha: 1)
    for y in 0..<code.size {
        for x in 0..<code.size where code[x, y] {
            ctx.fill(CGRect(x: (x + 4) * scale, y: side - (y + 5) * scale,
                            width: scale, height: scale))
        }
    }
    return ctx.makeImage()
}

/// What `CIDetector` reads in an image: the scan a phone would make.
private func decodeQR(_ image: CGImage) -> [String] {
    let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                              options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
    return (detector?.features(in: CIImage(cgImage: image)) ?? [])
        .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
}

func runQRCodesTests(_ t: TestRunner) {
    t.section("QR codes — encoder")

    t.test("Reed–Solomon matches the HELLO WORLD 1-M vector") {
        let data: [UInt8] = [32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17]
        t.equal(QRReedSolomon.remainder(of: data, degree: 10),
                [196, 35, 39, 119, 235, 215, 231, 226, 93, 23])
    }

    t.test("the format information of level M follows the ISO table") {
        let table = [0b101010000010010, 0b101000100100101, 0b101111001111100, 0b101101101001011,
                     0b100010111111001, 0b100000011001110, 0b100111110010111, 0b100101010100000]
        for mask in 0..<8 { t.equal(QRCode.formatBits(mask: mask), table[mask], "mask \(mask)") }
        t.equal(QRCode.versionBits(version: 7), 0x07C94, "version 7")
        t.equal(QRCode.versionBits(version: 40), 0x28C69, "version 40")
    }

    t.test("byte capacity at level M, from version 1 to 40") {
        let expected = [1: 14, 2: 26, 3: 42, 4: 62, 5: 84, 6: 106, 7: 122, 10: 213, 20: 666, 40: 2331]
        for (version, bytes) in expected {
            t.equal(QRCode.byteCapacity(version: version), bytes, "version \(version)")
        }
    }

    t.test("the smallest version that holds the text is chosen") {
        t.equal(try QRCode.encode(String(repeating: "a", count: 14)).version, 1)
        t.equal(try QRCode.encode(String(repeating: "a", count: 15)).version, 2)
        let largest = try QRCode.encode(String(repeating: "a", count: 2331))
        t.equal(largest.version, 40)
        t.equal(largest.size, 177)
    }

    t.test("module by module identical to CIQRCodeGenerator at the same mask") {
        let inputs = ["https://example.com/project",
                      "hello, world",
                      "https://deckset.example/talks/2026/qr?utm_source=slides&id=42",
                      String(repeating: "lorem ipsum dolor sit amet ", count: 12),
                      String(repeating: "x", count: 900)]
        for text in inputs {
            guard let oracle = coreImageMatrix(text) else { return t.fail("no CoreImage output") }
            guard let mask = formatMask(size: oracle.size, dark: oracle.dark) else {
                return t.fail("unreadable format in the CoreImage code for \(text.prefix(20))")
            }
            let code = try QRCode.encode(text, mask: mask)
            t.equal(code.size, oracle.size, "size for «\(text.prefix(20))»")
            guard code.size == oracle.size else { continue }
            var differences = 0
            for y in 0..<code.size {
                for x in 0..<code.size where code[x, y] != oracle.dark(x, y) { differences += 1 }
            }
            t.equal(differences, 0, "modules differing for «\(text.prefix(20))» (v\(code.version), mask \(mask))")
        }
    }

    t.test("a code drawn from the encoder decodes back to its text") {
        for text in ["https://example.com/project", "HELLO WORLD", "a\tb\nc ~!@#$%^&*()",
                     String(repeating: "0123456789", count: 60),
                     String(repeating: "abc", count: 777)] {
            let code = try QRCode.encode(text)
            guard let image = bitmap(of: code, scale: 6) else { return t.fail("no bitmap") }
            t.equal(decodeQR(image), [text], "v\(code.version) mask \(code.mask)")
        }
    }

    t.test("invalid content is rejected with its reason") {
        t.equal(Result { try QRCode.validate("") }.error, .empty)
        t.equal(Result { try QRCode.validate("café") }.error, .nonASCII("é"))
        t.equal(Result { try QRCode.validate("hi 👋") }.error, .nonASCII("👋"))
        t.equal(Result { try QRCode.validate("a\u{07}b") }.error, .unsupportedCharacter(7))
        t.equal(Result { try QRCode.validate(String(repeating: "a", count: 2332)) }.error,
                .tooLong(bytes: 2332))
        t.isTrue((try? QRCode.validate("tab\tand\nnewline")) != nil, "tab and newline are fine")
        t.isTrue(QRCodeError.nonASCII("é").description.contains("é"), "the reason names the character")
    }

    runQRCodesSlideTests(t)
}

private func runQRCodesSlideTests(_ t: TestRunner) {
    t.section("QR codes — on the slide")

    func qrBlocks(_ source: String) -> [Block] { qrParse(source).slides[0].foreground }
    func qrNodes(_ result: SlideLayoutResult) -> [QRSlideNode] {
        result.content.compactMap { $0.node as? QRSlideNode }
    }

    t.test("a ```qr fence becomes a QR block with its description") {
        let parsed = qrBlocks("# T\n\n```qr, [.description: Open the project website]\nhttps://example.com/project\n```")
        t.equal(parsed.count, 2)
        guard case .qr(let code)? = parsed.last else { return t.fail("not a QR block") }
        t.equal(code.definition, "https://example.com/project")
        t.equal(code.description, "Open the project website")

        guard case .qr(let quoted)? = qrBlocks("```QR, [.desc: \"The site\"]\n  https://x.example  \n\n```").first
        else { return t.fail("QR is case-insensitive") }
        t.equal(quoted.definition, "https://x.example", "trimmed")
        t.equal(quoted.description, "The site")
    }

    t.test("an empty ```qr fence is kept, to show its error") {
        guard case .qr(let code)? = qrBlocks("```qr\n\n```").first else {
            return t.fail("an empty fence must stay a QR block")
        }
        t.equal(code.definition, "")
        guard case .code? = qrBlocks("```qrcode\nx\n```").first else {
            return t.fail("another language stays code")
        }
    }

    t.test("colours: the theme's when they contrast, swapped on dark, black on white otherwise") {
        let ink = ColorValue(red: 0.1, green: 0.1, blue: 0.15)
        let paper = ColorValue(red: 0.98, green: 0.96, blue: 0.92)
        t.equal(QRColors.resolve(foreground: ink, background: paper),
                QRColors(dark: ink, light: paper), "light theme kept")
        t.equal(QRColors.resolve(foreground: paper, background: ink),
                QRColors(dark: ink, light: paper), "dark theme swapped")
        t.equal(QRColors.resolve(foreground: ColorValue(red: 0.6, green: 0.6, blue: 0.6),
                                 background: .white),
                QRColors(dark: .black, light: .white), "too little contrast")
        t.equal(QRColors.resolve(foreground: ink.withAlpha(0.8), background: paper),
                QRColors(dark: .black, light: .white), "a translucent colour")
        t.close(QRColors.contrastRatio(.black, .white), 21, 0.01, "WCAG ratio")
    }

    t.test("the layout makes a square QR node, half the content height at most") {
        let result = try qrLaidOut("```qr\nhttps://example.com/project\n```")
        guard let node = qrNodes(result).first else { return t.fail("no QR node") }
        t.isTrue(node.kind == .image, "spaced like an image")
        guard case .code(let code) = node.content else { return t.fail("not a code") }
        t.equal(code.version, 3)
        t.isTrue(node.side > 100, "a readable size: \(node.side)")
        t.isTrue(node.side <= result.size.height * 0.5, "at most half the slide")
        t.isTrue(node.side <= node.size.width, "within the column")
        t.equal(node.size.height, node.side)
    }

    t.test("the code shrinks with the autoscale") {
        let body = (1...14).map { "Line \($0) of a long paragraph" }.joined(separator: "\n\n")
        let natural = try qrLaidOut("```qr\nhttps://example.com\n```")
        let scaled = try qrLaidOut("[.autoscale: true]\n\n\(body)\n\n```qr\nhttps://example.com\n```")
        guard let big = qrNodes(natural).first, let small = qrNodes(scaled).first else {
            return t.fail("no QR node")
        }
        t.isTrue(scaled.didAutoscale, "the slide autoscaled")
        t.isTrue(small.side < big.side, "\(small.side) < \(big.side)")
    }

    t.test("invalid content draws an error tile and raises a warning") {
        let source = "# Fine\n\n---\n\n```qr\ncafé\n```"
        let deck = qrParse(source)
        let warnings = DeckPerfect.engineWarnings(for: deck)
        t.equal(warnings.count, 1)
        t.equal(warnings.first?.slideIndex, 2)
        t.isTrue(warnings.first?.message.contains("QR code") ?? false, warnings.first?.message ?? "")
        t.isTrue(warnings.first?.message.contains("é") ?? false, "the reason is included")
        t.equal(DeckPerfect.engineWarnings(for: qrParse("```qr\nhttps://ok.example\n```")).count, 0)

        let result = try qrLaidOut("```qr\ncafé\n```")
        guard let node = qrNodes(result).first, case .failure(let reason) = node.content else {
            return t.fail("expected an error tile")
        }
        t.isTrue(reason.contains("ASCII"), reason)
        t.isTrue(node.side > 0, "the tile has a size")
    }

    t.test("rasterised at a fractional scale the modules stay sharp and the code scans") {
        let text = "https://example.com/project"
        let result = try qrLaidOut("```qr\n\(text)\n```")
        let width = 1371, height = Int((CGFloat(width) * result.size.height / result.size.width).rounded())
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return t.fail("no context") }
        ctx.scaleBy(x: CGFloat(width) / result.size.width, y: CGFloat(height) / result.size.height)
        SlideDrawer(images: ImageLoader(baseURL: qrTmp), debugFrames: false)
            .draw(result, in: ctx, canvasSize: result.size)
        guard let image = ctx.makeImage(), let data = ctx.data else { return t.fail("no image") }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var levels: Set<UInt8> = []
        for i in 0..<(width * height) { levels.insert(pixels[i * 4 + 1]) }
        t.isTrue(levels.count <= 2, "no anti-aliased edges: \(levels.count) grey levels")
        t.equal(decodeQR(image), [text])
    }

    t.test("in the PDF the code is vector and decodes on a dark theme") {
        let text = "https://example.com/dark"
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("qr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("deck.md")
        try "theme: dark\n\n```qr\n\(text)\n```\n".write(to: source, atomically: true, encoding: .utf8)
        let pdfURL = dir.appendingPathComponent("deck.pdf")
        let report = try DeckPerfect.render(markdownAt: source, to: pdfURL)
        t.equal(report.warnings.count, 0, "no warnings")

        guard let document = CGPDFDocument(pdfURL as CFURL), let page = document.page(at: 1),
              let resources = page.dictionary.flatMap({ dict -> CGPDFDictionaryRef? in
                  var out: CGPDFDictionaryRef?
                  return CGPDFDictionaryGetDictionary(dict, "Resources", &out) ? out : nil
              }) else { return t.fail("no PDF page") }
        var xobjects: CGPDFDictionaryRef?
        let hasImages = CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects)
            && CGPDFDictionaryGetCount(xobjects!) > 0
        t.isFalse(hasImages, "no bitmap in the page")

        // Rasterised the way `sips` or Preview would, then scanned.
        let box = page.getBoxRect(.mediaBox)
        let width = Int(box.width * 2), height = Int(box.height * 2)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return t.fail("no context") }
        ctx.scaleBy(x: 2, y: 2)
        ctx.drawPDFPage(page)
        guard let image = ctx.makeImage() else { return t.fail("no image") }
        t.equal(decodeQR(image), [text])
    }
}

private extension Result where Failure == Error {
    init(_ body: () throws -> Success) {
        do { self = .success(try body()) } catch { self = .failure(error) }
    }
    var error: QRCodeError? {
        if case .failure(let error) = self { return error as? QRCodeError }
        return nil
    }
}
