import Foundation
import CoreGraphics

/// The raw representation of a theme file, with the keys of the JSON theme
/// format: `identifier`, `name`, `stylesheet`, `variants`.
public struct ThemeDocument {
    public var identifier: String
    public var name: String
    public var stylesheet: [String: ThemeGroup]
    public var variants: [ThemeVariant]

    public init(identifier: String, name: String,
                stylesheet: [String: ThemeGroup], variants: [ThemeVariant]) {
        self.identifier = identifier
        self.name = name
        self.stylesheet = stylesheet
        self.variants = variants
    }
}

/// A contextual group of the stylesheet (`base`, `split`, `only-header`, …).
/// Every field is optional: the non-`base` groups declare only the deltas.
public struct ThemeGroup {
    public var style: [String: ThemeStyle] = [:]
    public var overrides: [String: ThemeStyle] = [:]   // `header.strong`, `header.emphasis`
    /// Partial: a group may redefine a single side.
    public var contentInsets: PartialEdgeInsets?
    public var footerInsets: PartialEdgeInsets?
    public var tableMargin: CGFloat?
    public var tableSeparatorHeight: CGFloat?
    public var filterIdentifier: String?
    public var filterConfiguration: [String: Double] = [:]
    public var layoutIdentifier: String?
    public var unorderedListBullet: String?
    public var quoteAuthorPrefix: String?
    public var leadingIndentForUnorderedList: CGFloat?
    public var leadingIndentForOrderedList: CGFloat?
    public var extendedLeadingIndentForOrderedList: CGFloat?

    public init() {}
}

/// The typographic attributes of a role. They carry the names used in the theme
/// JSON, and translate directly into `NSAttributedString` attributes.
public struct ThemeStyle {
    public var font: String?
    public var size: CGFloat?
    public var weight: String?
    public var traits: [String] = []
    public var kern: CGFloat?
    public var alignment: TextAlign?
    public var lineHeightMultiple: CGFloat?
    public var paragraphSpacing: CGFloat?
    public var paragraphSpacingBefore: CGFloat?
    public var letterCase: LetterCase?
    public var underlineStyle: Int?

    public init() {}

    /// Overlays the fields defined in `other`.
    public func merging(_ other: ThemeStyle) -> ThemeStyle {
        var out = self
        if let v = other.font { out.font = v }
        if let v = other.size { out.size = v }
        if let v = other.weight { out.weight = v }
        if !other.traits.isEmpty { out.traits = other.traits }
        if let v = other.kern { out.kern = v }
        if let v = other.alignment { out.alignment = v }
        if let v = other.lineHeightMultiple { out.lineHeightMultiple = v }
        if let v = other.paragraphSpacing { out.paragraphSpacing = v }
        if let v = other.paragraphSpacingBefore { out.paragraphSpacingBefore = v }
        if let v = other.letterCase { out.letterCase = v }
        if let v = other.underlineStyle { out.underlineStyle = v }
        return out
    }
}

public enum TextAlign: String {
    case left, center, right, justified, natural
}

public enum LetterCase: String {
    case none, uppercase, lowercase, capitalize
}

public struct EdgeInsets {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }

    public static let zero = EdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

    /// Overlays only the declared sides (partial groups redefine just one).
    public func merging(_ other: PartialEdgeInsets) -> EdgeInsets {
        EdgeInsets(top: other.top ?? top, left: other.left ?? left,
                   bottom: other.bottom ?? bottom, right: other.right ?? right)
    }
}

public struct PartialEdgeInsets {
    public var top: CGFloat?
    public var left: CGFloat?
    public var bottom: CGFloat?
    public var right: CGFloat?
    public init(top: CGFloat? = nil, left: CGFloat? = nil,
                bottom: CGFloat? = nil, right: CGFloat? = nil) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// A linear gradient over the whole slide: `"backgroundGradient": { "colors":
/// ["#…", "#…"], "locations": [0, 1], "angle": 90 }`. The angle is in degrees,
/// clockwise from left → right (90 runs top → bottom), as in PowerPoint.
public struct BackgroundGradient: Equatable {
    public var colors: [ColorValue]
    /// 0…1, one per colour; evenly spread when absent or mismatched.
    public var locations: [CGFloat]
    public var angle: CGFloat

    public init(colors: [ColorValue], locations: [CGFloat] = [], angle: CGFloat = 90) {
        self.colors = colors
        self.locations = locations.count == colors.count ? locations
            : colors.indices.map { colors.count > 1 ? CGFloat($0) / CGFloat(colors.count - 1) : 0 }
        self.angle = angle
    }

    /// The colour of the middle of the gradient: what text legibility is judged against.
    public var averageColor: ColorValue {
        guard let first = colors.first else { return .white }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        for color in colors { red += color.red; green += color.green; blue += color.blue }
        let n = CGFloat(colors.count)
        return colors.count == 1 ? first : ColorValue(red: red / n, green: green / n, blue: blue / n)
    }
}

/// A colour scheme of the theme.
public struct ThemeVariant {
    public var name: String
    public var swatchColor: ColorValue?
    public var backgroundColor: ColorValue
    /// Drawn over `backgroundColor`, under any picture.
    public var backgroundGradient: BackgroundGradient?
    /// A picture filling every slide (aspect fill), resolved against the
    /// theme file's folder: `"backgroundImage": "Company/background.png"`.
    public var backgroundImage: URL?
    public var codeColors: [ColorValue] = []
    public var roleColors: [String: ColorValue] = [:]      // `paragraph`, `header1`, `link`, …
    public var overrideColors: [String: ColorValue] = [:]  // `header.strong`, `header.emphasis`
    public var filterIdentifier: String?
    /// Some variants declare the filter as a plain colour: `"filter": "#6200EE"`.
    public var filterColor: ColorValue?

    public init(name: String, backgroundColor: ColorValue) {
        self.name = name
        self.backgroundColor = backgroundColor
    }
}
