import Foundation
import CryptoKit
import CoreText

/// The themes the MCP server can list, inspect, apply and edit: the bundled
/// ones, immutable, and a user library of `.dptheme` packages: ZIP archives of
/// the theme JSON (`theme.json`), its pictures and its fonts (`ThemePackage`).
/// Plain JSON files (deprecated, kept for compatibility) still load, and become
/// packages the first time they are changed.
///
/// The library lives in `~/Library/Application Support/deckperfect/Themes`
/// (`DECKPERFECT_THEMES_DIR` overrides it). Files are edited as JSON
/// dictionaries, so the keys deckperfect does not know survive every edit.
/// Only the MCP server reads the library: the command line without `--mcp`
/// keeps loading themes as it always did.
public final class ThemeLibrary {
    public static var defaultDirectory: URL {
        if let raw = ProcessInfo.processInfo.environment["DECKPERFECT_THEMES_DIR"], !raw.isEmpty {
            return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/deckperfect/Themes")
    }

    public let directory: URL

    /// The extension of the theme packages the library writes.
    static let fileExtension = "dptheme"
    /// What it reads: its packages, and the plain JSON theme files of other
    /// software (deprecated, read for compatibility only).
    static let readableExtensions: Set<String> = [fileExtension, "json", "ds" + "theme"]

    public init(directory: URL) {
        self.directory = directory
    }

    /// One theme of the catalogue.
    struct Entry {
        var id: String
        var name: String
        var builtIn: Bool
        /// The file of a library theme; `nil` for the bundled ones.
        var url: URL?
        /// The JSON text, as stored.
        var source: String
        /// The pictures and fonts of its package, by path inside the archive.
        var files: [String: Data] = [:]
        var document: ThemeDocument
        /// SHA-256 of the source: what `expectedRevision` is compared with.
        var revision: String { ThemeLibrary.digest(source) }
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Reading

    var builtIns: [Entry] {
        BuiltInThemes.names
            .compactMap { id in
                guard let source = BuiltInThemes.source(named: id),
                      let document = try? ThemeLoader().load(source) else { return nil }
                return Entry(id: id, name: document.name, builtIn: true, url: nil,
                             source: source, document: document)
            }
    }

    /// The library themes that load, and the files that do not, with why.
    func libraryEntries() -> (entries: [Entry], problems: [String]) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return ([], []) }
        var entries: [Entry] = []
        var problems: [String] = []
        let builtInIDs = Set(builtIns.map(\.id))
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where ThemeLibrary.readableExtensions.contains(url.pathExtension.lowercased()) {
            do {
                let package = try ThemePackage(contentsOf: url)
                let document = try ThemeLoader().load(package, folder: directory)
                // A library theme cannot shadow a bundled one: the bundled
                // identifiers are what a deck written for any machine refers to.
                guard !builtInIDs.contains(document.identifier.lowercased()) else {
                    problems.append("\(url.lastPathComponent): the identifier «\(document.identifier)»"
                                    + " belongs to a bundled theme — ignored")
                    continue
                }
                entries.append(Entry(id: document.identifier, name: document.name, builtIn: false,
                                     url: url, source: package.source, files: package.files,
                                     document: document))
            } catch {
                problems.append("\(url.lastPathComponent): \(error)")
            }
        }
        return (entries.sorted { $0.name.lowercased() < $1.name.lowercased() }, problems)
    }

    /// Bundled first, then the library by name.
    func allEntries() -> [Entry] { builtIns + libraryEntries().entries }

    /// The theme with this identifier, compared without case.
    func entry(id: String) throws -> Entry {
        let key = id.lowercased()
        guard let found = allEntries().first(where: { $0.id.lowercased() == key }) else {
            let known = allEntries().map(\.id).joined(separator: ", ")
            throw ToolError("THEME_NOT_FOUND", "no theme with ID «\(id)» (known: \(known))")
        }
        return found
    }

    /// The theme a `theme:` directive names: by name or identifier, ignoring
    /// case and spaces, as `BuiltInThemes` does for the bundled ones.
    func resolve(directive name: String) -> Entry? {
        let normalize = { (s: String) in s.lowercased().replacingOccurrences(of: " ", with: "") }
        let key = normalize(name)
        return allEntries().first { normalize($0.id) == key || normalize($0.name) == key }
    }

    /// What a `theme:` directive must say to find this theme again: its name,
    /// unless the name would read back as something else — the parser splits
    /// on commas, and `resolve` ignores case and spaces — then its identifier.
    func directiveName(for entry: Entry) -> String {
        guard !entry.name.contains(","), resolve(directive: entry.name)?.id == entry.id else { return entry.id }
        return entry.name
    }

    /// The 0-based index of a variant ID: the 1-based number as `-v` takes it,
    /// or the name of the variant.
    static func variantIndex(_ id: String?, in document: ThemeDocument) throws -> Int {
        guard let id else { return 0 }
        if let number = Int(id), number >= 1, number <= document.variants.count { return number - 1 }
        if let index = document.variants.firstIndex(where: { $0.name.lowercased() == id.lowercased() }) {
            return index
        }
        let known = document.variants.enumerated().map { "\($0.offset + 1) (\($0.element.name))" }
        throw ToolError("VARIANT_NOT_FOUND", "the theme «\(document.name)» has no variant «\(id)»"
                        + " (variants: \(known.joined(separator: ", ")))")
    }

    // MARK: - Writing

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func check(_ entry: Entry, expectedRevision: String?) throws {
        guard !entry.builtIn else {
            throw ToolError("BUILT_IN_THEME", "«\(entry.name)» is a bundled theme and cannot be changed:"
                            + " clone it with create_theme first")
        }
        if let expectedRevision, expectedRevision != entry.revision {
            throw ToolError("REVISION_MISMATCH", "the theme changed since it was inspected"
                            + " (revision \(entry.revision)); inspect it again")
        }
    }

    /// Parses a theme source into an editable JSON value.
    private func json(of entry: Entry) throws -> JSON {
        let sanitized = ThemeLoader.sanitizeJSON(entry.source)
        let value = try JSON.parse(sanitized)
        guard case .object = value else {
            throw ToolError("INVALID_THEME", "the theme file is not a JSON object")
        }
        return value
    }

    /// Writes a theme package after checking it still loads: a customisation
    /// must never leave a file the renderer refuses. `files` are the pictures
    /// and fonts of the package the theme came from; pictures outside it (a
    /// plain JSON theme's, relative to the library) and the fonts it uses that
    /// macOS does not ship are packed in too.
    @discardableResult
    private func write(_ value: JSON, to requested: URL, files: [String: Data] = [:]) throws -> Entry {
        // A plain JSON file of other software becomes a package with our extension.
        let url = requested.deletingPathExtension().appendingPathExtension(ThemeLibrary.fileExtension)
        let package: ThemePackage
        let document: ThemeDocument
        do {
            package = try ThemePackage.packing(source: value.pretty + "\n", baseURL: directory,
                                               existing: files).package
            document = try ThemeLoader().load(package, folder: directory)
        } catch {
            throw ToolError("INVALID_THEME", "the result would not load: \(error)")
        }
        try ensureDirectory()
        try package.write(to: url)
        if requested.standardizedFileURL != url.standardizedFileURL {
            try? FileManager.default.removeItem(at: requested)
        }
        return Entry(id: document.identifier, name: document.name, builtIn: false,
                     url: url, source: package.source, files: package.files, document: document)
    }

    /// A fresh identifier from the name: `My Talk` → `my-talk`, then `my-talk-2`.
    private func freshIdentifier(for name: String) -> String {
        let base = DocumentationIndex.slugify(name)
        let taken = Set(allEntries().map { $0.id.lowercased() })
        var candidate = base
        var counter = 2
        while taken.contains(candidate)
                || FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate + "." + ThemeLibrary.fileExtension).path) {
            candidate = "\(base)-\(counter)"
            counter += 1
        }
        return candidate
    }

    /// Clones a theme under a new name. With a variant, the copy keeps that
    /// variant alone: it is the palette the user picked.
    func create(from id: String, variant: String?, name: String, expectedRevision: String?) throws -> Entry {
        let source = try entry(id: id)
        if let expectedRevision, expectedRevision != source.revision {
            throw ToolError("REVISION_MISMATCH", "the theme changed since it was inspected"
                            + " (revision \(source.revision)); inspect it again")
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("INVALID_NAME", "the name is empty") }
        if allEntries().contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            throw ToolError("NAME_TAKEN", "a theme named «\(trimmed)» already exists")
        }
        var value = try json(of: source)
        if variant != nil {
            let index = try ThemeLibrary.variantIndex(variant, in: source.document)
            if let variants = value["variants"]?.arrayValue, variants.indices.contains(index) {
                value.set("variants", [variants[index]])
            }
        }
        let identifier = freshIdentifier(for: trimmed)
        value.set("identifier", .string(identifier))
        value.set("name", .string(trimmed))
        return try write(value, to: directory.appendingPathComponent(identifier + "." + ThemeLibrary.fileExtension),
                         files: source.files)
    }

    /// Builds a theme from a PowerPoint file and saves it into the library,
    /// under `name` or the file's name. Returns the entry and what could not be
    /// carried over.
    func importPowerPoint(at url: URL, name: String?) throws -> (entry: Entry, result: PowerPointThemeImporter.Result) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError("FILE_NOT_FOUND", "no file at \(url.path)")
        }
        let trimmed = (name ?? url.deletingPathExtension().lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("INVALID_NAME", "the name is empty") }
        if allEntries().contains(where: { $0.name.lowercased() == trimmed.lowercased() }) {
            throw ToolError("NAME_TAKEN", "a theme named «\(trimmed)» already exists")
        }
        let identifier = freshIdentifier(for: trimmed)
        let result: PowerPointThemeImporter.Result
        do {
            result = try PowerPointThemeImporter().importTheme(from: url, name: trimmed, identifier: identifier,
                                                               assetFolder: ThemePackage.imageFolder)
        } catch {
            throw ToolError("IMPORT_FAILED", "\(error)")
        }
        let entry = try write(try JSON.parse(result.source),
                              to: directory.appendingPathComponent(identifier + "." + ThemeLibrary.fileExtension),
                              files: result.assets)
        return (entry, result)
    }

    /// Changes the name, never the identifier: decks and documents that refer
    /// to the theme by identifier keep working.
    func rename(id: String, name: String, expectedRevision: String?) throws -> Entry {
        let current = try entry(id: id)
        try check(current, expectedRevision: expectedRevision)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("INVALID_NAME", "the name is empty") }
        if allEntries().contains(where: { $0.id != current.id && $0.name.lowercased() == trimmed.lowercased() }) {
            throw ToolError("NAME_TAKEN", "a theme named «\(trimmed)» already exists")
        }
        var value = try json(of: current)
        value.set("name", .string(trimmed))
        return try write(value, to: current.url!, files: current.files)
    }

    func remove(id: String, expectedRevision: String?) throws -> Entry {
        let current = try entry(id: id)
        try check(current, expectedRevision: expectedRevision)
        try FileManager.default.removeItem(at: current.url!)
        return current
    }

    // MARK: - Customisation

    /// The roles whose sizes `textScale` scales; `headerScale` scales the headers.
    static let textRoles = ["paragraph", "strong", "emphasis", "link", "listItem", "code",
                            "inlineCodeBlock", "blockQuote", "quoteAuthor", "footer", "slideNumber",
                            "footnote", "tableHeader", "tableCell", "math"]
    static let headerRoles = (1...6).map { "header\($0)" }

    /// The style category of the theme editor and where it lands in the theme
    /// format: the style role (or the override key), and the colour key of the
    /// variant.
    struct Category {
        var styleKey: String?
        var overrideKey: String?
        var colorKey: String?
        /// The roles its `textScale` scales.
        var scaledRoles: [String]
        var fields: Set<String>
    }

    static let textFields: Set<String> = ["color", "fontID", "alignment", "lineHeight", "textScale", "letterCase"]

    static let categories: [String: Category] = [
        "background": Category(colorKey: "backgroundColor", scaledRoles: [], fields: ["color"]),
        "text": Category(styleKey: "paragraph", colorKey: "paragraph", scaledRoles: ["paragraph"], fields: textFields),
        "textStrong": Category(styleKey: "strong", colorKey: "strong", scaledRoles: ["strong"], fields: textFields),
        "textEmphasis": Category(styleKey: "emphasis", colorKey: "emphasis", scaledRoles: ["emphasis"], fields: textFields),
        "header": Category(styleKey: "header1", colorKey: "header1", scaledRoles: headerRoles, fields: textFields),
        "headerStrong": Category(overrideKey: "header.strong", colorKey: "header.strong", scaledRoles: [],
                                 fields: ["color", "fontID", "letterCase"]),
        "headerEmphasis": Category(overrideKey: "header.emphasis", colorKey: "header.emphasis", scaledRoles: [],
                                   fields: ["color", "fontID", "letterCase"]),
        "footer": Category(styleKey: "footer", colorKey: "footer", scaledRoles: ["footer"], fields: textFields),
        "slideNumber": Category(styleKey: "slideNumber", colorKey: "slideNumber", scaledRoles: ["slideNumber"],
                                fields: textFields),
        "footnote": Category(styleKey: "footnote", colorKey: "footnote", scaledRoles: ["footnote"],
                             fields: ["color", "fontID", "lineHeight", "textScale"]),
        "link": Category(styleKey: "link", colorKey: "link", scaledRoles: ["link"],
                         fields: ["color", "fontID", "lineHeight", "textScale"]),
        "code": Category(styleKey: "code", colorKey: nil, scaledRoles: ["code", "inlineCodeBlock"],
                         fields: ["fontID", "lineHeight", "textScale", "colors"]),
        "quote": Category(styleKey: "blockQuote", colorKey: "blockQuote", scaledRoles: ["blockQuote"],
                          fields: textFields.union(["authorColor", "authorFontID", "authorAlignment",
                                                    "authorLineHeight", "authorTextScale"])),
        "list": Category(styleKey: "listItem", colorKey: "listItem", scaledRoles: [],
                         fields: ["color", "alignment", "bulletCharacter", "bulletIndent", "orderedBulletIndent"]),
        "table": Category(colorKey: "tableSeparator", scaledRoles: [],
                          fields: ["separatorColor", "margin", "separatorHeight"]),
    ]

    /// Applies the changes of `customize_theme` and writes the theme.
    func customize(id: String, variant: String?, changes: JSON, expectedRevision: String?) throws -> Entry {
        let current = try entry(id: id)
        try check(current, expectedRevision: expectedRevision)
        let variantIndex = try ThemeLibrary.variantIndex(variant, in: current.document)
        var editor = ThemeEditor(root: try json(of: current), variantIndex: variantIndex)

        if let color = changes["backgroundColor"]?.stringValue { editor.setColor("backgroundColor", color) }
        // The body colour covers bold and italic too: a variant that gives them
        // colours of their own would otherwise leave them in the old palette,
        // unreadable on a new background. textStrong/textEmphasis set them apart.
        if let color = changes["textColor"]?.stringValue {
            for role in ["paragraph", "strong", "emphasis"] { editor.setColor(role, color) }
        }
        if let color = changes["headerColor"]?.stringValue { editor.setColor("header1", color) }
        if let scale = changes["textScale"]?.doubleValue {
            editor.scale(roles: ThemeLibrary.textRoles, to: scale, key: "text")
        }
        if let scale = changes["headerScale"]?.doubleValue {
            editor.scale(roles: ThemeLibrary.headerRoles, to: scale, key: "header")
        }
        for style in changes["styles"]?.arrayValue ?? [] {
            try apply(style, with: &editor)
        }
        return try write(editor.root, to: current.url!, files: current.files)
    }

    private func apply(_ style: JSON, with editor: inout ThemeEditor) throws {
        guard let kind = style["kind"]?.stringValue, let category = ThemeLibrary.categories[kind] else {
            throw ToolError("INVALID_ARGUMENTS", "unknown style kind «\(style["kind"]?.serialized ?? "")»")
        }
        let given = Set((style.objectValue ?? []).map(\.0)).subtracting(["kind"])
        let unsupported = given.subtracting(category.fields)
        guard unsupported.isEmpty else {
            throw ToolError("INVALID_ARGUMENTS", "the «\(kind)» style does not take "
                            + unsupported.sorted().joined(separator: ", ")
                            + " (it takes \(category.fields.sorted().joined(separator: ", ")))")
        }
        guard !given.isEmpty else {
            throw ToolError("INVALID_ARGUMENTS", "the «\(kind)» style changes nothing")
        }

        // Writes one attribute of the style or of the override.
        func set(_ attribute: String, _ value: JSON?, role: String? = nil) {
            if let role {
                editor.setStyle(role, attribute, value)
            } else if let key = category.styleKey {
                editor.setStyle(key, attribute, value)
            } else if let key = category.overrideKey {
                editor.setOverride(key, attribute, value)
            }
        }

        if let color = style["color"]?.stringValue, let key = category.colorKey {
            if category.overrideKey != nil { editor.setOverrideColor(key, color) } else { editor.setColor(key, color) }
        }
        if let font = style["fontID"]?.stringValue {
            try ThemeLibrary.requireFont(font)
            set("font", .string(font))
            if kind == "code" { set("font", .string(font), role: "inlineCodeBlock") }
        }
        if let alignment = style["alignment"]?.stringValue { set("alignment", .string(alignment)) }
        if let lineHeight = style["lineHeight"]?.doubleValue { set("lineHeightMultiple", .number(lineHeight)) }
        if let scale = style["textScale"]?.doubleValue {
            editor.scale(roles: category.scaledRoles, to: scale, key: "style:\(kind)")
        }
        if let letterCase = style["letterCase"]?.stringValue {
            let mapped: JSON? = ["upper": "uppercase", "title": "capitalize",
                                 "noUpper": "none", "lower": "lowercase"][letterCase].map { .string($0) }
            set("letterCase", mapped)   // `default` and `reset` remove the override
        }
        // Quote author.
        if let color = style["authorColor"]?.stringValue { editor.setColor("quoteAuthor", color) }
        if let font = style["authorFontID"]?.stringValue {
            try ThemeLibrary.requireFont(font)
            set("font", .string(font), role: "quoteAuthor")
        }
        if let alignment = style["authorAlignment"]?.stringValue {
            set("alignment", .string(alignment), role: "quoteAuthor")
        }
        if let lineHeight = style["authorLineHeight"]?.doubleValue {
            set("lineHeightMultiple", .number(lineHeight), role: "quoteAuthor")
        }
        if let scale = style["authorTextScale"]?.doubleValue {
            editor.scale(roles: ["quoteAuthor"], to: scale, key: "style:quoteAuthor")
        }
        // Code palette.
        if let colors = style["colors"]?.arrayValue {
            guard colors.count == 5 else {
                throw ToolError("INVALID_ARGUMENTS", "code colors are exactly five: keyword, comment,"
                                + " string, number, plain")
            }
            editor.setVariantValue("codeColors", .array(colors))
        }
        // Lists.
        if let bullet = style["bulletCharacter"]?.stringValue {
            editor.setGroupValue("unorderedListBullet", .string(bullet))
        }
        if let indent = style["bulletIndent"]?.doubleValue {
            editor.setGroupValue("leadingIndentForUnorderedList", .number(indent))
        }
        if let indent = style["orderedBulletIndent"]?.doubleValue {
            editor.setGroupValue("leadingIndentForOrderedList", .number(indent))
        }
        // Tables.
        if let color = style["separatorColor"]?.stringValue { editor.setColor("tableSeparator", color) }
        if let margin = style["margin"]?.doubleValue { editor.setTableValue("margin", .number(margin)) }
        if let height = style["separatorHeight"]?.doubleValue {
            editor.setTableValue("separatorHeight", .number(height))
        }
    }

    /// A font ID must be the exact PostScript name of an installed face:
    /// accepting anything would only move the error to the render.
    static func requireFont(_ postScriptName: String) throws {
        guard FontCatalogue.face(postScriptName: postScriptName) != nil else {
            throw ToolError("FONT_NOT_FOUND", "no installed font has the PostScript name «\(postScriptName)»"
                            + " — use list_fonts to find one")
        }
    }
}

/// Edits the JSON of a theme: the `base` group of the stylesheet, the base of
/// one variant, and the scales already applied.
struct ThemeEditor {
    var root: JSON
    let variantIndex: Int

    /// `stylesheet.base.<key>`.
    func group() -> JSON { root["stylesheet"]?["base"] ?? [:] }

    mutating func setGroup(_ group: JSON) {
        var stylesheet = root["stylesheet"] ?? [:]
        stylesheet.set("base", group)
        root.set("stylesheet", stylesheet)
    }

    mutating func setGroupValue(_ key: String, _ value: JSON) {
        var base = group()
        base.set(key, value)
        setGroup(base)
    }

    mutating func setTableValue(_ key: String, _ value: JSON) {
        var table = group()["table"] ?? [:]
        table.set(key, value)
        setGroupValue("table", table)
    }

    mutating func setStyle(_ role: String, _ attribute: String, _ value: JSON?) {
        var styles = group()["style"] ?? [:]
        var style = styles[role] ?? [:]
        if let value { style.set(attribute, value) } else { style.remove(attribute) }
        styles.set(role, style)
        setGroupValue("style", styles)
    }

    mutating func setOverride(_ key: String, _ attribute: String, _ value: JSON?) {
        var overrides = group()["overrides"] ?? [:]
        var style = overrides[key] ?? [:]
        if let value { style.set(attribute, value) } else { style.remove(attribute) }
        overrides.set(key, style)
        setGroupValue("overrides", overrides)
    }

    /// `variants[i].base.<key>`.
    mutating func setVariantValue(_ key: String, _ value: JSON) {
        guard var variants = root["variants"]?.arrayValue, variants.indices.contains(variantIndex) else { return }
        var variant = variants[variantIndex]
        var base = variant["base"] ?? [:]
        base.set(key, value)
        variant.set("base", base)
        variants[variantIndex] = variant
        root.set("variants", .array(variants))
    }

    mutating func setColor(_ key: String, _ hex: String) {
        setVariantValue(key, .string(hex.uppercased()))
    }

    mutating func setOverrideColor(_ key: String, _ hex: String) {
        guard let variants = root["variants"]?.arrayValue, variants.indices.contains(variantIndex) else { return }
        var overrides = variants[variantIndex]["base"]?["overrides"] ?? [:]
        overrides.set(key, .string(hex.uppercased()))
        setVariantValue("overrides", overrides)
    }

    /// Scales the sizes of the roles, in every group of the stylesheet, so that
    /// the overall factor becomes `scale`. Roles without a size of their own
    /// inherit the scaled one (`strong` from `paragraph`). The factor already applied is kept in
    /// the file: asking twice for 1.2 leaves the sizes at 1.2, not 1.44.
    mutating func scale(roles: [String], to scale: Double, key: String) {
        var scales = root["deckperfect-scales"] ?? [:]
        let previous = scales[key]?.doubleValue ?? 1
        let factor = scale / previous
        scales.set(key, .number(scale))
        root.set("deckperfect-scales", scales)
        guard factor != 1, var stylesheet = root["stylesheet"], let groups = stylesheet.objectValue else { return }

        for (name, var group) in groups {
            guard var styles = group["style"], let pairs = styles.objectValue else { continue }
            for (role, var style) in pairs where roles.contains(role) {
                guard let size = style["size"]?.doubleValue else { continue }
                style.set("size", .number((size * factor * 100).rounded() / 100))
                styles.set(role, style)
            }
            group.set("style", styles)
            stylesheet.set(name, group)
        }
        root.set("stylesheet", stylesheet)
    }
}

extension JSON {
    /// Removes a key of an object.
    mutating func remove(_ key: String) {
        guard case .object(let pairs) = self else { return }
        self = .object(pairs.filter { $0.0 != key })
    }
}
