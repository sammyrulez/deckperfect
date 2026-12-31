import Foundation
import CoreGraphics

public enum ThemeLoaderError: Error, CustomStringConvertible {
    case unreadable(URL)
    case malformedJSON(String)
    case missingStylesheet
    case missingBaseStylesheet
    case noVariants

    public var description: String {
        switch self {
        case .unreadable(let url): return "Cannot read the theme: \(url.path)"
        case .malformedJSON(let detail): return "Invalid theme JSON: \(detail)"
        case .missingStylesheet: return "The theme has no 'stylesheet' key"
        case .missingBaseStylesheet: return "The stylesheet has no 'base' group"
        case .noVariants: return "The theme has no variants"
        }
    }
}

/// Loads a theme: a `.dptheme` package (a ZIP of `theme.json`, its pictures
/// and its fonts, see `ThemePackage`). Plain JSON text is still accepted for
/// compatibility with other software (deprecated, undocumented).
/// These files use permissive JSON (trailing commas, comments), so the text is
/// normalised before being handed to JSONSerialization.
public struct ThemeLoader {
    public init() {}

    /// A package's pictures and fonts are unpacked and its fonts registered;
    /// the relative paths of a plain JSON file are resolved against its folder.
    public func load(contentsOf url: URL) throws -> ThemeDocument {
        let package = try ThemePackage(contentsOf: url)
        return try load(package, folder: url.deletingLastPathComponent())
    }

    /// `folder` is where the relative paths of a package without files point.
    public func load(_ package: ThemePackage, folder: URL?) throws -> ThemeDocument {
        let base = try package.materialize() ?? folder
        return try load(package.source, baseURL: base)
    }

    /// `baseURL` is the folder of the theme file: a relative `backgroundImage`
    /// is resolved against it (against the current directory without one).
    public func load(_ text: String, baseURL: URL? = nil) throws -> ThemeDocument {
        let sanitized = ThemeLoader.sanitizeJSON(text)
        guard let data = sanitized.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ThemeLoaderError.malformedJSON("parsing fallito dopo la normalizzazione")
        }
        guard let rawStylesheet = root["stylesheet"] as? [String: Any] else {
            throw ThemeLoaderError.missingStylesheet
        }
        guard rawStylesheet["base"] != nil else { throw ThemeLoaderError.missingBaseStylesheet }

        var groups: [String: ThemeGroup] = [:]
        for (key, value) in rawStylesheet {
            guard let dict = value as? [String: Any] else { continue }
            groups[key] = parseGroup(dict)
        }

        var variants: [ThemeVariant] = []
        for raw in (root["variants"] as? [[String: Any]] ?? []) {
            if let variant = parseVariant(raw, baseURL: baseURL) { variants.append(variant) }
        }
        if variants.isEmpty {
            variants = [ThemeVariant(name: "default", backgroundColor: .white)]
        }

        return ThemeDocument(identifier: root["identifier"] as? String ?? "custom",
                             name: root["name"] as? String ?? "Custom",
                             stylesheet: groups,
                             variants: variants)
    }

    // MARK: - JSON normalisation

    /// Removes `//` and `/* */` comments, and trailing commas before `}` or `]`.
    static func sanitizeJSON(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        var inString = false
        var escaped = false
        var i = text.startIndex

        while i < text.endIndex {
            let c = text[i]
            if inString {
                out.append(c)
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
                i = text.index(after: i)
                continue
            }
            if c == "\"" { inString = true; out.append(c); i = text.index(after: i); continue }
            if c == "/" {
                let next = text.index(after: i)
                if next < text.endIndex, text[next] == "/" {
                    while i < text.endIndex, text[i] != "\n" { i = text.index(after: i) }
                    continue
                }
                if next < text.endIndex, text[next] == "*" {
                    var j = text.index(after: next)
                    while j < text.endIndex {
                        if text[j] == "*", text.index(after: j) < text.endIndex,
                           text[text.index(after: j)] == "/" {
                            j = text.index(j, offsetBy: 2)
                            break
                        }
                        j = text.index(after: j)
                    }
                    i = j
                    continue
                }
            }
            out.append(c)
            i = text.index(after: i)
        }

        // Trailing commas
        var cleaned = ""
        cleaned.reserveCapacity(out.count)
        let chars = Array(out)
        var k = 0
        while k < chars.count {
            if chars[k] == "," {
                var j = k + 1
                while j < chars.count, chars[j].isWhitespace { j += 1 }
                if j < chars.count, chars[j] == "}" || chars[j] == "]" {
                    k += 1
                    continue
                }
            }
            cleaned.append(chars[k])
            k += 1
        }
        return cleaned
    }

    // MARK: - Parsing

    private func parseGroup(_ dict: [String: Any]) -> ThemeGroup {
        var group = ThemeGroup()

        if let styles = dict["style"] as? [String: Any] {
            for (role, value) in styles {
                if let styleDict = value as? [String: Any] {
                    group.style[role] = parseStyle(styleDict)
                } else if let number = value as? NSNumber {
                    // `leadingIndentForUnorderedList` and friends appear inside
                    // `style` in some themes: collect them anyway.
                    assignIndent(role, CGFloat(number.doubleValue), to: &group)
                }
            }
        }
        if let overrides = dict["overrides"] as? [String: Any] {
            for (key, value) in overrides {
                if let styleDict = value as? [String: Any] {
                    group.overrides[key] = parseStyle(styleDict)
                }
            }
        }
        if let insets = dict["contentInsets"] as? [String: Any] {
            group.contentInsets = parseInsets(insets)
        }
        if let insets = dict["footerInsets"] as? [String: Any] {
            group.footerInsets = parseInsets(insets)
        }
        if let table = dict["table"] as? [String: Any] {
            group.tableMargin = number(table["margin"])
            group.tableSeparatorHeight = number(table["separatorHeight"])
        }
        if let filter = dict["filter"] as? [String: Any] {
            group.filterIdentifier = filter["identifier"] as? String
            if let config = filter["configuration"] as? [String: Any] {
                for (k, v) in config {
                    if let n = v as? NSNumber { group.filterConfiguration[k] = n.doubleValue }
                }
            }
        }
        if let layout = dict["layout"] as? [String: Any] {
            group.layoutIdentifier = layout["identifier"] as? String
        }
        group.unorderedListBullet = dict["unorderedListBullet"] as? String
        group.quoteAuthorPrefix = dict["quoteAuthorPrefix"] as? String
        group.leadingIndentForUnorderedList = number(dict["leadingIndentForUnorderedList"])
            ?? group.leadingIndentForUnorderedList
        group.leadingIndentForOrderedList = number(dict["leadingIndentForOrderedList"])
            ?? group.leadingIndentForOrderedList
        group.extendedLeadingIndentForOrderedList = number(dict["extendedLeadingIndentForOrderedList"])
            ?? group.extendedLeadingIndentForOrderedList
        return group
    }

    private func assignIndent(_ key: String, _ value: CGFloat, to group: inout ThemeGroup) {
        switch key {
        case "leadingIndentForUnorderedList": group.leadingIndentForUnorderedList = value
        case "leadingIndentForOrderedList": group.leadingIndentForOrderedList = value
        case "extendedLeadingIndentForOrderedList": group.extendedLeadingIndentForOrderedList = value
        default: break
        }
    }

    private func parseInsets(_ dict: [String: Any]) -> PartialEdgeInsets {
        PartialEdgeInsets(top: number(dict["top"]), left: number(dict["left"]),
                          bottom: number(dict["bottom"]), right: number(dict["right"]))
    }

    private func parseStyle(_ dict: [String: Any]) -> ThemeStyle {
        var style = ThemeStyle()
        style.font = dict["font"] as? String
        style.size = number(dict["size"])
        style.weight = dict["weight"] as? String
        if let traits = dict["traits"] as? [String] { style.traits = traits }
        else if let trait = dict["traits"] as? String { style.traits = [trait] }
        style.kern = number(dict["kern"])
        if let alignment = dict["alignment"] as? String {
            style.alignment = TextAlign(rawValue: alignment.lowercased())
        }
        style.lineHeightMultiple = number(dict["lineHeightMultiple"])
        style.paragraphSpacing = number(dict["paragraphSpacing"])
        style.paragraphSpacingBefore = number(dict["paragraphSpacingBefore"])
        if let letterCase = dict["letterCase"] as? String {
            style.letterCase = LetterCase(rawValue: letterCase.lowercased())
        }
        if let underline = dict["underlineStyle"] as? NSNumber {
            style.underlineStyle = underline.intValue
        }
        return style
    }

    private func parseVariant(_ dict: [String: Any], baseURL: URL?) -> ThemeVariant? {
        guard let base = dict["base"] as? [String: Any] else { return nil }
        let background = ColorValue(base["backgroundColor"] as? String ?? "#FFFFFF") ?? .white
        var variant = ThemeVariant(name: dict["name"] as? String ?? "scheme",
                                   backgroundColor: background)
        if let swatch = dict["swatchColor"] as? String { variant.swatchColor = ColorValue(swatch) }
        if let codes = base["codeColors"] as? [String] {
            variant.codeColors = codes.compactMap { ColorValue($0) }
        }
        if let overrides = base["overrides"] as? [String: Any] {
            for (key, value) in overrides {
                if let hex = value as? String, let color = ColorValue(hex) {
                    variant.overrideColors[key] = color
                }
            }
        }
        if let gradient = base["backgroundGradient"] as? [String: Any] {
            let colors = (gradient["colors"] as? [String] ?? []).compactMap { ColorValue($0) }
            if colors.count >= 2 {
                let locations = (gradient["locations"] as? [NSNumber] ?? []).map { CGFloat($0.doubleValue) }
                variant.backgroundGradient = BackgroundGradient(colors: colors, locations: locations,
                                                                angle: number(gradient["angle"]) ?? 90)
            }
        }
        if let path = base["backgroundImage"] as? String, !path.isEmpty {
            variant.backgroundImage = ThemeLoader.resolve(path, against: baseURL)
        }
        for (key, value) in base {
            guard key != "backgroundColor", key != "codeColors", key != "overrides",
                  key != "filter", key != "backgroundGradient", key != "backgroundImage" else { continue }
            if let hex = value as? String, let color = ColorValue(hex) {
                variant.roleColors[key] = color
            }
        }
        if let filter = base["filter"] as? [String: Any] {
            variant.filterIdentifier = filter["identifier"] as? String
        } else if let hex = base["filter"] as? String {
            variant.filterColor = ColorValue(hex)
        }
        return variant
    }

    /// A path of the theme as a file URL: absolute (or `~`) as it is, relative
    /// against the folder `baseURL` — a folder even when written without the
    /// trailing slash — or against the current directory without one.
    static func resolve(_ path: String, against baseURL: URL?) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded) }
        let folder = baseURL.map { URL(fileURLWithPath: $0.path, isDirectory: true) }
        return URL(fileURLWithPath: expanded, relativeTo: folder).absoluteURL
    }

    private func number(_ value: Any?) -> CGFloat? {
        guard let n = value as? NSNumber else { return nil }
        return CGFloat(n.doubleValue)
    }
}
