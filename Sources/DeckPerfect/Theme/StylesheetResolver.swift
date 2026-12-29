import Foundation
import CoreGraphics

/// Applies the cascade of contextual groups and produces a `Stylesheet`.
///
/// The order is the one in `SlideAttributes.groupKeys`: `base` first, then the
/// single groups, and finally the combined ones (`split.only-header`). Every
/// group declares only the deltas against the previous one.
public final class StylesheetResolver {
    private let theme: ThemeDocument
    private let variantIndex: Int
    private var cache: [SlideAttributes: Stylesheet] = [:]

    public init(theme: ThemeDocument, variantIndex: Int = 0) {
        self.theme = theme
        self.variantIndex = max(0, min(variantIndex, max(theme.variants.count - 1, 0)))
    }

    public var variant: ThemeVariant {
        theme.variants.isEmpty
            ? ThemeVariant(name: "default", backgroundColor: .white)
            : theme.variants[variantIndex]
    }

    public var themeName: String { theme.name }

    /// Resolves, memoising the result.
    public func stylesheet(for attributes: SlideAttributes) -> Stylesheet {
        if let cached = cache[attributes] { return cached }
        let resolved = build(attributes)
        cache[attributes] = resolved
        return resolved
    }

    private func build(_ attributes: SlideAttributes) -> Stylesheet {
        var sheet = Stylesheet()
        let variant = self.variant

        // --- 1. merge the raw attributes, group after group
        var rawStyles: [String: ThemeStyle] = [:]
        var rawOverrides: [String: ThemeStyle] = [:]

        for key in attributes.groupKeys {
            guard let group = theme.stylesheet[key] else { continue }
            for (role, style) in group.style {
                rawStyles[role] = (rawStyles[role] ?? ThemeStyle()).merging(style)
            }
            for (role, style) in group.overrides {
                rawOverrides[role] = (rawOverrides[role] ?? ThemeStyle()).merging(style)
            }
            if let insets = group.contentInsets {
                sheet.contentInsets = sheet.contentInsets.merging(insets)
            }
            if let insets = group.footerInsets {
                sheet.footerInsets = sheet.footerInsets.merging(insets)
            }
            if let v = group.tableMargin { sheet.tableMargin = v }
            if let v = group.tableSeparatorHeight { sheet.tableSeparatorHeight = v }
            if let v = group.unorderedListBullet { sheet.unorderedListBullet = v }
            if let v = group.quoteAuthorPrefix { sheet.quoteAuthorPrefix = v }
            if let v = group.leadingIndentForUnorderedList { sheet.leadingIndentForUnorderedList = v }
            if let v = group.leadingIndentForOrderedList { sheet.leadingIndentForOrderedList = v }
            if let v = group.extendedLeadingIndentForOrderedList {
                sheet.extendedLeadingIndentForOrderedList = v
            }
            if let v = group.filterIdentifier { sheet.filterIdentifier = v }
            if !group.filterConfiguration.isEmpty { sheet.filterConfiguration = group.filterConfiguration }
            if let v = group.layoutIdentifier { sheet.layoutIdentifier = v }
        }
        if let v = variant.filterIdentifier { sheet.filterIdentifier = v }
        if let v = variant.filterColor { sheet.filterColor = v }

        // --- 2. from the contextual groups to one `ResolvedStyle` per role
        sheet.backgroundColor = variant.backgroundColor
        sheet.backgroundGradient = variant.backgroundGradient
        sheet.backgroundImage = variant.backgroundImage
        sheet.codeColors = variant.codeColors

        let defaultTextColor: ColorValue = variant.roleColors["paragraph"]
            ?? (variant.backgroundColor.isLight ? .black : .white)

        var roles: [StyleRole] = [
            .paragraph, .emphasis, .strong, .footer, .slideNumber, .footnote,
            .listItem, .code, .inlineCodeBlock, .math, .blockQuote, .quoteAuthor,
            .tableHeader, .tableCell, .presenterNotes, .link,
        ]
        roles.append(contentsOf: StyleRole.allHeaderLevels)

        for role in roles {
            sheet.styles[role] = resolve(role: role, rawStyles: rawStyles,
                                         variant: variant, defaultColor: defaultTextColor)
        }

        for (key, style) in rawOverrides {
            // The `header.strong` key inherits from `strong`.
            let baseRoleKey = key.split(separator: ".").last.map(String.init) ?? key
            let baseRole = StylesheetResolver.role(forKey: baseRoleKey) ?? .strong
            var resolved = sheet.style(baseRole)
            apply(style, to: &resolved)
            if let color = variant.overrideColors[key] { resolved.color = color }
            sheet.overrides[key] = resolved
        }

        if let separator = variant.roleColors["tableSeparator"] {
            sheet.tableSeparatorColor = separator
        } else {
            sheet.tableSeparatorColor = defaultTextColor.withAlpha(0.3)
        }

        return sheet
    }

    /// Resolves a role by walking up the inheritance chain (`header3` → `header2` → …).
    private func resolve(role: StyleRole, rawStyles: [String: ThemeStyle],
                         variant: ThemeVariant, defaultColor: ColorValue) -> ResolvedStyle {
        var chain: [StyleRole] = []
        var current: StyleRole? = role
        while let r = current {
            chain.append(r)
            current = r.inheritsFrom
        }

        var style = ResolvedStyle(color: defaultColor)
        // From the most generic to the most specific.
        for r in chain.reversed() {
            if let raw = rawStyles[r.key] { apply(raw, to: &style) }
        }

        // Colour: the variant may define it per role, otherwise it is inherited.
        var colorRole: StyleRole? = role
        while let r = colorRole {
            if let color = variant.roleColors[r.key] { style.color = color; break }
            colorRole = r.inheritsFrom
        }

        // The roles with weight semantics have a default even without a theme.
        switch role {
        case .strong where rawStyles["strong"] == nil:
            style.weight = .bold
        case .emphasis where rawStyles["emphasis"] == nil:
            style.italic = true
        default:
            break
        }
        return style
    }

    private func apply(_ raw: ThemeStyle, to style: inout ResolvedStyle) {
        if let v = raw.font { style.fontName = v }
        if let v = raw.size { style.size = v }
        if let v = raw.weight { style.weight = FontWeight(v) }
        if !raw.traits.isEmpty {
            let lower = raw.traits.map { $0.lowercased() }
            if lower.contains("italic") { style.italic = true }
            if lower.contains("bold") { style.weight = .bold }
        }
        if let v = raw.kern { style.kern = v }
        if let v = raw.alignment { style.alignment = v }
        if let v = raw.lineHeightMultiple { style.lineHeightMultiple = v }
        if let v = raw.paragraphSpacing { style.paragraphSpacing = v }
        if let v = raw.paragraphSpacingBefore { style.paragraphSpacingBefore = v }
        if let v = raw.letterCase { style.letterCase = v }
        if let v = raw.underlineStyle { style.underlineStyle = v }
    }

    static func role(forKey key: String) -> StyleRole? {
        switch key {
        case "paragraph": return .paragraph
        case "emphasis": return .emphasis
        case "strong": return .strong
        case "footer": return .footer
        case "slideNumber": return .slideNumber
        case "footnote": return .footnote
        case "listItem": return .listItem
        case "code": return .code
        case "inlineCodeBlock": return .inlineCodeBlock
        case "math": return .math
        case "blockQuote": return .blockQuote
        case "quoteAuthor": return .quoteAuthor
        case "tableHeader": return .tableHeader
        case "tableCell": return .tableCell
        case "presenterNotes": return .presenterNotes
        case "link": return .link
        default:
            if key.hasPrefix("header"), let level = Int(key.dropFirst(6)) {
                return .header(level)
            }
            return nil
        }
    }
}
