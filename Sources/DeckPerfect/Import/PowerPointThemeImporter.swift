import Foundation
import CoreGraphics
import ImageIO

/// Reads the look of a PowerPoint file (`.pptx`, `.potx`) and writes it as a
/// deckperfect theme: the colour scheme, the heading and body fonts, the type
/// scale, alignment and capitals of the slide master, its background colour and
/// the content margins of its placeholders.
///
/// The theme is built on the `plain` theme, so that every contextual group the
/// cascade knows (`split`, `only-header`, `4-by-3`, …) is there; what the
/// PowerPoint file says replaces fonts, sizes, alignment, letter case, insets
/// and the colour variants. Pictures, logos and image backgrounds of the master
/// are not carried over: the theme format has no place for them.
public struct PowerPointThemeImporter {

    public struct Result {
        /// The theme, as `.dstheme` JSON text that `ThemeLoader` accepts.
        public var source: String
        /// Files the theme refers to (the background picture), by path relative
        /// to the folder the theme is saved in: write them there.
        public var assets: [String: Data] = [:]
        public var document: ThemeDocument
        /// What could not be carried over, or will not render as in PowerPoint.
        public var warnings: [String]
        /// One line per thing found, for the command line and the MCP tool.
        public var summary: [String]
    }

    public struct ImportError: Error, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    public init() {}

    /// Reads `url` and builds a theme called `name` (default: the file name).
    /// `assetFolder` is the folder, relative to where the theme will be saved,
    /// that receives its pictures (default: the identifier).
    public func importTheme(from url: URL, name: String? = nil, identifier: String? = nil,
                            assetFolder: String? = nil) throws -> Result {
        let archive: ZipArchive
        do {
            archive = try ZipArchive(url: url)
        } catch let error as ZipArchive.Error {
            throw ImportError("\(url.lastPathComponent): \(error)")
        }
        let themeName = name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? url.deletingPathExtension().lastPathComponent
        let slug = identifier ?? DocumentationIndex.slugify(themeName)
        let finalIdentifier = slug.isEmpty ? "powerpoint-theme" : slug
        return try build(Package(archive: archive), name: themeName, identifier: finalIdentifier,
                         assetFolder: assetFolder ?? finalIdentifier)
    }

    // MARK: - The parts of the package

    /// The XML parts of the file, found through the relationships as
    /// PowerPoint itself does, with the conventional paths as a fallback.
    struct Package {
        let archive: ZipArchive

        func xml(_ path: String) throws -> XMLDocument? {
            guard let data = try archive.contents(of: path) else { return nil }
            return try XMLDocument(data: data, options: [])
        }

        /// The targets of a part's relationships, by type suffix
        /// (`slideMaster`, `theme`, `slideLayout`), as archive paths.
        func related(_ part: String, type: String) throws -> [String] {
            let folder = (part as NSString).deletingLastPathComponent
            let rels = folder + "/_rels/" + (part as NSString).lastPathComponent + ".rels"
            guard let doc = try xml(rels) else { return [] }
            return doc.elements(named: "Relationship").compactMap { element in
                guard let kind = element.attr("Type"), kind.hasSuffix("/" + type),
                      let target = element.attr("Target") else { return nil }
                return Package.resolve(target, from: folder)
            }
        }

        /// The id → path map of a part's relationships.
        func relationships(_ part: String) throws -> [String: String] {
            let folder = (part as NSString).deletingLastPathComponent
            let rels = folder + "/_rels/" + (part as NSString).lastPathComponent + ".rels"
            guard let doc = try xml(rels) else { return [:] }
            var map: [String: String] = [:]
            for element in doc.elements(named: "Relationship") {
                if let id = element.attr("Id"), let target = element.attr("Target") {
                    map[id] = Package.resolve(target, from: folder)
                }
            }
            return map
        }

        static func resolve(_ target: String, from folder: String) -> String {
            var parts = target.hasPrefix("/") ? [] : folder.split(separator: "/").map(String.init)
            for piece in target.split(separator: "/") {
                switch piece {
                case ".": continue
                case "..": if !parts.isEmpty { parts.removeLast() }
                default: parts.append(String(piece))
                }
            }
            return parts.joined(separator: "/")
        }
    }

    // MARK: - Building

    func build(_ package: Package, name: String, identifier: String, assetFolder: String) throws -> Result {
        guard let presentation = try package.xml("ppt/presentation.xml") else {
            throw ImportError("no ppt/presentation.xml: not a PowerPoint presentation or template")
        }
        var warnings: [String] = []
        var summary: [String] = []

        // Slide size, in points (12700 EMU each). PowerPoint's default 16:9 is 960 × 540.
        let sizeElement = presentation.elements(named: "sldSz").first
        let slideWidth = (sizeElement?.attr("cx").flatMap(Double.init) ?? 12_192_000) / 12_700
        let slideHeight = (sizeElement?.attr("cy").flatMap(Double.init) ?? 6_858_000) / 12_700
        let ratio = slideWidth / max(slideHeight, 1)
        let is4by3 = ratio < 1.55
        let reference = is4by3 ? AspectRatio.fourByThree.size : AspectRatio.sixteenByNine.size
        let scale = Double(reference.width) / slideWidth
        summary.append(String(format: "slide %.0f × %.0f pt (%@), scaled ×%.2f", slideWidth, slideHeight,
                              is4by3 ? "4:3" : "16:9", scale))

        // The first slide master, and its theme.
        let presentationRels = try package.relationships("ppt/presentation.xml")
        let masterID = presentation.elements(named: "sldMasterId").first?.attr("id")
        let relatedMaster = try package.related("ppt/presentation.xml", type: "slideMaster").first
        let masterPath = masterID.flatMap { presentationRels[$0] } ?? relatedMaster
            ?? "ppt/slideMasters/slideMaster1.xml"
        guard let master = try package.xml(masterPath) else {
            throw ImportError("the slide master \(masterPath) is missing")
        }
        let themePath = (try package.related(masterPath, type: "theme").first) ?? "ppt/theme/theme1.xml"
        guard let theme = try package.xml(themePath) else {
            throw ImportError("the theme \(themePath) is missing")
        }

        // Colours.
        var scheme: [String: ColorValue] = [:]
        if let clrScheme = theme.elements(named: "clrScheme").first {
            for slot in clrScheme.children?.compactMap({ $0 as? XMLElement }) ?? [] {
                if let key = slot.localName, let color = Self.literalColor(in: slot) {
                    scheme[key] = color
                }
            }
        }
        guard scheme["dk1"] != nil, scheme["lt1"] != nil else {
            throw ImportError("the theme has no colour scheme (dk1, lt1)")
        }
        var colorMap = ["bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2"]
        if let map = master.elements(named: "clrMap").first {
            for attribute in map.attributes ?? [] {
                if let key = attribute.localName, let value = attribute.stringValue { colorMap[key] = value }
            }
        }
        let palette = Palette(scheme: scheme, map: colorMap)
        summary.append("colours: " + ["dk1", "lt1", "dk2", "lt2", "accent1", "accent2", "accent3",
                                      "accent4", "accent5", "accent6", "hlink"]
            .compactMap { key in scheme[key].map { "\(key) \($0.hexString)" } }.joined(separator: ", "))

        // Fonts.
        let majorFont = theme.elements(named: "majorFont").first?.firstChild(named: "latin")?.attr("typeface")?.nilIfEmpty
        let minorFont = theme.elements(named: "minorFont").first?.firstChild(named: "latin")?.attr("typeface")?.nilIfEmpty
        func resolveFont(_ typeface: String?, fallback: String?) -> String? {
            guard let typeface = typeface?.nilIfEmpty else { return fallback }
            switch typeface {
            case "+mj-lt": return majorFont
            case "+mn-lt": return minorFont
            default: return typeface.hasPrefix("+") ? fallback : typeface
            }
        }

        // Text styles of the master: the master's text styles, then the list
        // style of its title and body placeholders, which wins (Google Slides
        // and many templates put the real sizes there).
        let shapes = master.elements(named: "sp")
        let titleShape = shapes.first { $0.placeholderType == "title" }
        let bodyShape = shapes.first { $0.placeholderType == "body" }
        func placeholderLevel(_ shape: XMLElement?) -> XMLElement? {
            shape?.firstChild(named: "txBody")?.firstChild(named: "lstStyle")?.firstChild(named: "lvl1pPr")
        }
        let title = TextLevel([master.elements(named: "titleStyle").first?.firstChild(named: "lvl1pPr"),
                               placeholderLevel(titleShape)], palette: palette)
        let body = TextLevel([master.elements(named: "bodyStyle").first?.firstChild(named: "lvl1pPr"),
                              placeholderLevel(bodyShape)], palette: palette)
        let headingFont = resolveFont(title.typeface, fallback: majorFont) ?? "Helvetica Neue"
        let textFont = resolveFont(body.typeface, fallback: minorFont) ?? "Helvetica Neue"
        summary.append("fonts: headings \(headingFont), text \(textFont)")
        for font in Set([headingFont, textFont]) where !FontResolver.shared.isInstalled(font) {
            warnings.append("the font «\(font)» is not installed: the render will substitute it"
                            + " (deckperfect --fonts, --substitute-font)")
        }

        let titleSize = (title.size ?? 44) * scale
        let bodySize = (body.size ?? 28) * scale
        summary.append(String(format: "sizes: title %.0f pt, body %.0f pt", titleSize, bodySize))

        // A title layout's bigger title, for slides with only a header.
        var titleSlideSize: Double?
        for layoutPath in try package.related(masterPath, type: "slideLayout") {
            guard let layout = try package.xml(layoutPath),
                  layout.rootElement()?.attr("type") == "title" else { continue }
            for shape in layout.elements(named: "sp") where shape.placeholderType == "ctrTitle" {
                if let size = shape.elements(named: "defRPr").first?.attr("sz").flatMap(Double.init) {
                    titleSlideSize = size / 100 * scale
                }
            }
        }

        // Background of the master: a colour, a gradient or a picture. A
        // `bgRef` points at one of the theme's background fill styles, whose
        // `phClr` is the colour the reference carries.
        var background: ColorValue?
        var gradientJSON: JSON?
        var picture: (data: Data, ext: String)?
        func readFill(_ fill: XMLElement, palette fillPalette: Palette, part: String) throws {
            switch fill.localName {
            case "solidFill":
                background = fillPalette.color(in: fill)
            case "gradFill":
                let stops = fill.elements(named: "gs").compactMap { stop -> (Double, ColorValue)? in
                    guard let color = fillPalette.color(in: stop) else { return nil }
                    return ((stop.attr("pos").flatMap(Double.init) ?? 0) / 100_000, color)
                }.sorted { $0.0 < $1.0 }
                guard stops.count >= 2 else {
                    background = stops.first?.1
                    return
                }
                var angle = 90.0
                if let linear = fill.firstChild(named: "lin") {
                    angle = (linear.attr("ang").flatMap(Double.init) ?? 0) / 60_000
                } else if fill.firstChild(named: "path") != nil {
                    warnings.append("the master background is a radial gradient: drawn as a linear one, top to bottom")
                }
                let gradient = BackgroundGradient(colors: stops.map(\.1), locations: stops.map { CGFloat($0.0) },
                                                  angle: CGFloat(angle))
                background = gradient.averageColor
                gradientJSON = .object([
                    ("colors", .array(stops.map { .string($0.1.hexString.uppercased()) })),
                    ("locations", .array(stops.map { .number(($0.0 * 1000).rounded() / 1000) })),
                    ("angle", .number(angle.rounded())),
                ])
                summary.append("background: gradient of \(stops.count) colours at \(Int(angle.rounded()))°")
            case "blipFill":
                guard let embed = fill.firstChild(named: "blip")?.attr("embed"),
                      let path = try package.relationships(part)[embed],
                      let data = try package.archive.contents(of: path) else {
                    warnings.append("the master background picture could not be found in the file")
                    return
                }
                let ext = (path as NSString).pathExtension.lowercased()
                guard ["png", "jpg", "jpeg", "gif", "tif", "tiff", "bmp", "heic", "svg"].contains(ext) else {
                    warnings.append("the master background picture is a .\(ext) file, which deckperfect cannot"
                                    + " draw: export it as PNG and set backgroundImage in the theme")
                    return
                }
                let blip = fill.firstChild(named: "blip")!
                let duotoneColors = blip.firstChild(named: "duotone").map { fillPalette.colors(in: $0) } ?? []
                let duotone = duotoneColors.count == 2 ? (duotoneColors[0], duotoneColors[1]) : nil
                let opacity = blip.firstChild(named: "alphaModFix")?.attr("amt").flatMap(Double.init)
                    .map { $0 / 100_000 }
                let base = background ?? fillPalette.mapped("bg1") ?? .white
                if ext != "svg", duotone != nil || opacity != nil,
                   let recolored = Self.recolor(data, duotone: duotone, opacity: opacity, over: base) {
                    picture = (recolored, "png")
                    summary.append("background picture recoloured as in PowerPoint"
                                   + (duotone != nil ? " (duotone)" : "") + (opacity != nil ? " (transparency)" : ""))
                } else {
                    picture = (data, ext == "jpeg" ? "jpg" : ext)
                }
                if let average = Self.averageColor(of: picture!.data) { background = average }
                summary.append("background: picture \((path as NSString).lastPathComponent)")
            case "pattFill":
                background = fill.firstChild(named: "bgClr").flatMap { fillPalette.color(in: $0) }
                warnings.append("the master background is a pattern: the theme uses its background colour")
            default:
                break
            }
        }
        if let bg = master.elements(named: "bg").first {
            if let properties = bg.firstChild(named: "bgPr"),
               let fill = properties.children?.compactMap({ $0 as? XMLElement }).first(where: {
                   ["solidFill", "gradFill", "blipFill", "pattFill"].contains($0.localName ?? "") }) {
                try readFill(fill, palette: palette, part: masterPath)
            } else if let reference = bg.firstChild(named: "bgRef") {
                let referenceColor = palette.color(in: reference)
                background = referenceColor
                let index = reference.attr("idx").flatMap(Int.init) ?? 0
                if index >= 1001,
                   let styles = theme.elements(named: "bgFillStyleLst").first?.children?
                    .compactMap({ $0 as? XMLElement }),
                   styles.indices.contains(index - 1001) {
                    var withPlaceholder = palette
                    if let referenceColor { withPlaceholder.scheme["phClr"] = referenceColor }
                    try readFill(styles[index - 1001], palette: withPlaceholder, part: themePath)
                }
            }
        }
        let masterPictures = master.elements(named: "pic").count
        if masterPictures > 0 {
            warnings.append("the slide master has \(masterPictures) picture(s) (a logo?): not carried over")
        }

        // Margins, from the title and body placeholders of the master.
        let titleFrame = titleShape?.frame
        let bodyFrame = bodyShape?.frame
        var insets: (top: Double, left: Double, bottom: Double, right: Double)?
        if let frames = [titleFrame, bodyFrame].compactMap({ $0 }).nilIfEmpty {
            let toPoints = scale / 12_700
            let left = frames.map { $0.minX }.min()! * toPoints
            let right = Double(reference.width) - frames.map { $0.maxX }.max()! * toPoints
            let top = frames.map { $0.minY }.min()! * toPoints
            let bottom = Double(reference.height) - frames.map { $0.maxY }.max()! * toPoints
            func clamp(_ value: Double, _ limit: Double) -> Double { (min(max(value, 16), limit)).rounded() }
            insets = (clamp(top, Double(reference.height) / 4), clamp(left, Double(reference.width) / 4),
                      clamp(bottom, Double(reference.height) / 4), clamp(right, Double(reference.width) / 4))
            summary.append("margins: top \(Int(insets!.top)), left \(Int(insets!.left)),"
                           + " bottom \(Int(insets!.bottom)), right \(Int(insets!.right)) pt")
        }

        // The theme.
        var value = try JSON.parse(ThemeLoader.sanitizeJSON(BuiltInThemes.plain))
        value.set("identifier", .string(identifier))
        value.set("name", .string(name))

        let headerRatios: [Double] = [58, 44, 34, 27, 23, 20].map { $0 / 58 }
        func style(_ role: String, _ edit: (inout JSON) -> Void) {
            value.update(["stylesheet", "base", "style", role], edit)
        }
        for (index, ratio) in headerRatios.enumerated() {
            style("header\(index + 1)") { header in
                header.set("size", .number((titleSize * ratio).rounded()))
                header.set("kern", .number(0))
                if index == 0 {
                    header.set("font", .string(headingFont))
                    header.set("weight", .string(title.bold ? "bold" : "regular"))
                    if let line = title.lineSpacing { header.set("lineHeightMultiple", .number(line)) }
                }
                if let alignment = title.alignment { header.set("alignment", .string(alignment)) }
                if title.uppercase { header.set("letterCase", .string("uppercase")) }
            }
        }
        let bodyFactor = bodySize / 30
        let textRoles: [String: Double] = ["paragraph": 30, "code": 24, "inlineCodeBlock": 27, "quoteAuthor": 24,
                                           "footer": 14, "slideNumber": 14, "footnote": 15,
                                           "tableHeader": 22, "tableCell": 22]
        for (role, size) in textRoles {
            style(role) { entry in
                entry.set("size", .number((size * bodyFactor).rounded()))
                if !["code", "inlineCodeBlock"].contains(role) { entry.set("font", .string(textFont)) }
            }
        }
        for role in ["strong", "emphasis", "presenterNotes"] {
            style(role) { $0.set("font", .string(textFont)) }
        }
        style("paragraph") { paragraph in
            paragraph.set("kern", .number(0))
            if let alignment = body.alignment { paragraph.set("alignment", .string(alignment)) }
            if let line = body.lineSpacing { paragraph.set("lineHeightMultiple", .number(line)) }
        }
        if let alignment = body.alignment { style("listItem") { $0.set("alignment", .string(alignment)) } }
        style("blockQuote") { quote in
            quote.set("font", .string(headingFont))
            quote.set("size", .number((titleSize * 42 / 58).rounded()))
            quote.set("kern", .number(0))
            quote.set("weight", .string(title.bold ? "bold" : "regular"))
        }
        for key in ["header.strong", "header.emphasis"] {
            value.update(["stylesheet", "base", "overrides", key]) { $0.set("font", .string(headingFont)) }
        }
        if let insets {
            let content = JSON.object([("top", .number(insets.top)), ("left", .number(insets.left)),
                                       ("bottom", .number(insets.bottom)), ("right", .number(insets.right))])
            value.update(["stylesheet", "base"]) { base in
                base.set("contentInsets", content)
                base.set("footerInsets", .object([("top", .number(0)), ("left", .number(insets.left)),
                                                  ("bottom", .number(max(16, (insets.bottom / 2).rounded()))),
                                                  ("right", .number(insets.right))]))
            }
            if is4by3 {
                value.update(["stylesheet", "4-by-3"]) { group in
                    group.set("contentInsets", .object([("left", .number(insets.left)), ("right", .number(insets.right))]))
                    group.set("footerInsets", .object([("left", .number(insets.left)), ("right", .number(insets.right))]))
                }
            }
        }
        // Slides with only a header: the title layout's size, or plain's proportion.
        let onlyHeader = titleSlideSize ?? titleSize * 86 / 58
        value.update(["stylesheet", "only-header", "style"]) { group in
            for (index, factor) in [1.0, 56.0 / 86, 40.0 / 86].enumerated() {
                group.set("header\(index + 1)", .object([("size", .number((onlyHeader * factor).rounded()))]))
            }
        }
        value.update(["stylesheet", "split.only-header", "style"]) { group in
            for (index, factor) in [44.0 / 86, 34.0 / 86, 27.0 / 86].enumerated() {
                group.set("header\(index + 1)", .object([("size", .number((onlyHeader * factor).rounded())),
                                                         ("kern", .number(0))]))
            }
        }

        // Colour variants.
        let main = Colors(background: background ?? palette.mapped("bg1") ?? .white,
                          text: body.color ?? palette.mapped("tx1") ?? .black,
                          title: title.color ?? palette.mapped("tx1") ?? .black,
                          palette: palette)
        var masterExtras: [(String, JSON)] = []
        var assets: [String: Data] = [:]
        if let gradientJSON { masterExtras.append(("backgroundGradient", gradientJSON)) }
        if let picture {
            let relative = assetFolder + "/background." + picture.ext
            assets[relative] = picture.data
            masterExtras.append(("backgroundImage", .string(relative)))
        }
        var variants = [main.variant(named: "master", extras: masterExtras)]
        // The dark background: of dk1 and dk2, the dark enough ones, the most
        // saturated first (a brand navy beats a plain black or grey).
        let dk = [palette.scheme["dk1"], palette.scheme["dk2"]].compactMap { $0 }
            .filter { $0.relativeLuminance < 0.12 }
            .max { $0.hsl.1 < $1.hsl.1 } ?? palette.scheme["dk1"]!
        let lt = palette.scheme["lt1"]!
        if main.background.isLight {
            variants.append(Colors(background: dk, text: lt, title: lt, palette: palette).variant(named: "dark"))
        } else {
            let darkTitle = palette.scheme["dk2"].flatMap { contrast($0, lt) >= 4.5 ? $0 : nil } ?? palette.scheme["dk1"]!
            variants.append(Colors(background: lt, text: palette.scheme["dk1"]!, title: darkTitle,
                                   palette: palette).variant(named: "light"))
        }
        if let accent = palette.scheme["accent1"] {
            let ink = contrast(lt, accent) >= contrast(palette.scheme["dk1"]!, accent) ? lt : palette.scheme["dk1"]!
            variants.append(Colors(background: accent, text: ink, title: ink, palette: palette, plainAccents: true)
                .variant(named: "accent"))
        }
        value.set("variants", .array(variants))
        summary.append("variants: " + ["master", main.background.isLight ? "dark" : "light", "accent"]
            .prefix(variants.count).joined(separator: ", "))

        let text = value.pretty + "\n"
        let document: ThemeDocument
        do {
            document = try ThemeLoader().load(text)
        } catch {
            throw ImportError("the theme built from the file does not load: \(error)")
        }
        return Result(source: text, assets: assets, document: document, warnings: warnings, summary: summary)
    }

    // MARK: - Colours

    /// The colour scheme of the theme with the master's colour map, which says
    /// what `bg1`, `tx1`, … stand for.
    struct Palette {
        var scheme: [String: ColorValue]
        var map: [String: String]

        func mapped(_ key: String) -> ColorValue? {
            scheme[map[key] ?? key] ?? scheme[key]
        }

        /// The colour of the first colour element inside `element` (a
        /// `solidFill`, a gradient stop, a `bgRef`), with its luminance tweaks.
        func color(in element: XMLElement) -> ColorValue? { colors(in: element).first }

        /// Every colour element directly inside `element`, in order (a `duotone` has two).
        func colors(in element: XMLElement) -> [ColorValue] {
            var out: [ColorValue] = []
            for child in element.children?.compactMap({ $0 as? XMLElement }) ?? [] {
                let base: ColorValue?
                switch child.localName {
                case "srgbClr": base = child.attr("val").flatMap { ColorValue("#" + $0) }
                case "sysClr": base = child.attr("lastClr").flatMap { ColorValue("#" + $0) }
                case "schemeClr": base = child.attr("val").flatMap { mapped($0) }
                default: continue
                }
                if let base { out.append(PowerPointThemeImporter.adjust(base, with: child)) }
            }
            return out
        }
    }

    /// The average colour of a picture: what the text over it is judged against.
    static func averageColor(of data: Data) -> ColorValue? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return ColorValue(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255)
    }

    /// A slot of the colour scheme: `<a:dk1><a:srgbClr val="…"/></a:dk1>`.
    static func literalColor(in slot: XMLElement) -> ColorValue? {
        for child in slot.children?.compactMap({ $0 as? XMLElement }) ?? [] {
            switch child.localName {
            case "srgbClr": return child.attr("val").flatMap { ColorValue("#" + $0) }
            case "sysClr": return child.attr("lastClr").flatMap { ColorValue("#" + $0) }
            default: continue
            }
        }
        return nil
    }

    /// `lumMod`, `lumOff`, `tint` and `shade`, the transforms PowerPoint's
    /// colour picker writes (values in thousandths of a percent).
    static func adjust(_ color: ColorValue, with element: XMLElement) -> ColorValue {
        // Applied in order, as PowerPoint does: each one works on the previous result.
        var result = color
        for modifier in element.children?.compactMap({ $0 as? XMLElement }) ?? [] {
            guard let raw = modifier.attr("val").flatMap(Double.init) else { continue }
            let amount = raw / 100_000
            var (h, s, l) = result.hsl
            switch modifier.localName {
            case "tint": result = result.blended(with: .white, amount: CGFloat(1 - amount)); continue
            case "shade": result = result.blended(with: .black, amount: CGFloat(1 - amount)); continue
            case "lumMod": l *= amount
            case "lumOff": l += amount
            case "satMod": s *= amount
            case "hueMod": h = (h * amount).truncatingRemainder(dividingBy: 1)
            default: continue
            }
            result = ColorValue(hue: h, saturation: min(max(s, 0), 1), lightness: min(max(l, 0), 1))
        }
        return result
    }

    /// A background picture as PowerPoint shows it: `duotone` maps its
    /// luminance from the first colour (dark) to the second (light), and
    /// `alphaModFix` lays it at that opacity over the background colour. The
    /// result is an opaque PNG; `nil` when the picture cannot be decoded.
    static func recolor(_ data: Data, duotone: (ColorValue, ColorValue)?, opacity: Double?,
                        over background: ColorValue) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bg = [Double(background.red), Double(background.green), Double(background.blue)]
        let dark = duotone.map { [Double($0.0.red), Double($0.0.green), Double($0.0.blue)] }
        let light = duotone.map { [Double($0.1.red), Double($0.1.green), Double($0.1.blue)] }
        let fixed = opacity ?? 1
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            var rgb = (0..<3).map { alpha > 0 ? Double(pixels[index + $0]) / 255 / alpha : 0 }
            if let dark, let light {
                let luminance = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
                rgb = (0..<3).map { dark[$0] + (light[$0] - dark[$0]) * luminance }
            }
            let coverage = alpha * fixed
            for channel in 0..<3 {
                let value = bg[channel] * (1 - coverage) + rgb[channel] * coverage
                pixels[index + channel] = UInt8((min(max(value, 0), 1) * 255).rounded())
            }
            pixels[index + 3] = 255
        }
        guard let output = context.makeImage() else { return nil }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, output, nil)
        return CGImageDestinationFinalize(destination) ? png as Data : nil
    }

    /// The colours of one variant, and the variant JSON derived from them.
    struct Colors {
        var background: ColorValue
        var text: ColorValue
        var title: ColorValue
        var palette: Palette
        /// On an accent background the accents themselves are illegible: use the text colour.
        var plainAccents = false

        /// An accent made legible on the background: pushed towards the text
        /// colour until it reaches a 3:1 contrast.
        func legible(_ key: String) -> ColorValue {
            guard !plainAccents, let accent = palette.scheme[key] else { return text }
            var color = accent
            var step: CGFloat = 0
            while contrast(color, background) < 3, step < 1 {
                step += 0.1
                color = accent.blended(with: text, amount: step)
            }
            return color
        }

        /// `extras` go into the variant's `base` beside the colours
        /// (`backgroundGradient`, `backgroundImage`).
        func variant(named name: String, extras: [(String, JSON)] = []) -> JSON {
            func hex(_ color: ColorValue) -> JSON { .string(color.hexString.uppercased()) }
            let muted = text.blended(with: background, amount: 0.4)
            let faint = text.blended(with: background, amount: 0.8)
            let link = palette.scheme["hlink"].map { _ in legible("hlink") } ?? legible("accent1")
            let base = JSON.object([
                ("backgroundColor", hex(background)),
                ("paragraph", hex(text)),
                ("header1", hex(title)),
                ("strong", hex(title)),
                ("emphasis", hex(text)),
                ("blockQuote", hex(title)),
                ("quoteAuthor", hex(muted)),
                ("link", hex(plainAccents ? text : link)),
                ("footer", hex(muted)),
                ("slideNumber", hex(muted)),
                ("footnote", hex(muted)),
                ("tableSeparator", hex(faint)),
                ("codeColors", .array([legible("accent1"), muted, legible("accent2"),
                                       legible("accent3"), text].map(hex))),
                ("overrides", .object([("header.strong", hex(legible("accent1"))),
                                       ("header.emphasis", hex(plainAccents ? text : legible("accent2")))])),
            ] + extras)
            return .object([("name", .string(name)), ("swatchColor", hex(background)), ("base", base)])
        }
    }

    /// The attributes of one level of a master text style.
    struct TextLevel {
        var size: Double?
        var bold = false
        var uppercase = false
        var alignment: String?
        var lineSpacing: Double?
        var typeface: String?
        var color: ColorValue?

        /// The levels in order: each one overrides what the previous ones said.
        init(_ levels: [XMLElement?], palette: Palette) {
            for level in levels.compactMap({ $0 }) { apply(level, palette: palette) }
        }

        private mutating func apply(_ level: XMLElement, palette: Palette) {
            switch level.attr("algn") {
            case "l": alignment = "left"
            case "ctr": alignment = "center"
            case "r": alignment = "right"
            case "just", "dist": alignment = "justified"
            default: break
            }
            if let percent = level.firstChild(named: "lnSpc")?.firstChild(named: "spcPct")?.attr("val")
                .flatMap(Double.init) {
                lineSpacing = (percent / 100_000 * 100).rounded() / 100
            }
            guard let run = level.firstChild(named: "defRPr") else { return }
            if let points = run.attr("sz").flatMap(Double.init) { size = points / 100 }
            if let flag = run.attr("b") { bold = flag == "1" || flag == "true" }
            if let letterCase = run.attr("cap") { uppercase = letterCase == "all" }
            if let face = run.firstChild(named: "latin")?.attr("typeface") { typeface = face }
            if let fill = run.firstChild(named: "solidFill").flatMap({ palette.color(in: $0) }) { color = fill }
        }
    }
}

/// WCAG 2.1 contrast ratio, as the QR codes and the charts compute it.
private func contrast(_ a: ColorValue, _ b: ColorValue) -> Double {
    QRColors.contrastRatio(a, b)
}

// MARK: - Helpers

extension ColorValue {
    /// Hue (0–1), saturation and lightness, as PowerPoint's luminance modifiers expect.
    var hsl: (Double, Double, Double) {
        let r = Double(red), g = Double(green), b = Double(blue)
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        guard maxV != minV else { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        switch maxV {
        case r: h = (g - b) / d + (g < b ? 6 : 0)
        case g: h = (b - r) / d + 2
        default: h = (r - g) / d + 4
        }
        h /= 6
        return (h, s, l)
    }

    init(hue h: Double, saturation s: Double, lightness l: Double) {
        guard s > 0 else { self.init(red: CGFloat(l), green: CGFloat(l), blue: CGFloat(l)); return }
        func channel(_ p: Double, _ q: Double, _ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        self.init(red: CGFloat(channel(p, q, h + 1.0 / 3)), green: CGFloat(channel(p, q, h)),
                  blue: CGFloat(channel(p, q, h - 1.0 / 3)))
    }
}

extension XMLNode {
    /// Every element with that local name, at any depth, whatever its namespace.
    func elements(named localName: String) -> [XMLElement] {
        ((try? nodes(forXPath: ".//*[local-name()='\(localName)']")) ?? []).compactMap { $0 as? XMLElement }
    }
}

extension XMLElement {
    /// An attribute by local name: `r:id` is found as `id`.
    func attr(_ localName: String) -> String? {
        attributes?.first { $0.localName == localName || $0.name == localName }?.stringValue
    }

    func firstChild(named localName: String) -> XMLElement? {
        children?.compactMap { $0 as? XMLElement }.first { $0.localName == localName }
    }

    /// `p:nvSpPr/p:nvPr/p:ph/@type` of a shape; a placeholder with no type is a body.
    var placeholderType: String? {
        guard let placeholder = elements(named: "ph").first else { return nil }
        return placeholder.attr("type") ?? "body"
    }

    /// The frame of a shape in EMU, from `p:spPr/a:xfrm`.
    var frame: CGRect? {
        guard let properties = firstChild(named: "spPr"), let transform = properties.firstChild(named: "xfrm"),
              let offset = transform.firstChild(named: "off"), let extent = transform.firstChild(named: "ext"),
              let x = offset.attr("x").flatMap(Double.init), let y = offset.attr("y").flatMap(Double.init),
              let cx = extent.attr("cx").flatMap(Double.init), let cy = extent.attr("cy").flatMap(Double.init)
        else { return nil }
        return CGRect(x: x, y: y, width: cx, height: cy)
    }
}

extension JSON {
    /// Edits the object at `path`, creating the missing levels.
    mutating func update(_ path: [String], _ edit: (inout JSON) -> Void) {
        guard let key = path.first else { edit(&self); return }
        var child = self[key] ?? .object([])
        child.update(Array(path.dropFirst()), edit)
        set(key, child)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
