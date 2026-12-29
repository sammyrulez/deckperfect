import Foundation
import CoreGraphics

/// A fully resolved style for a role: no optionals left, no cascade left.
public struct ResolvedStyle {
    public var fontName: String
    public var size: CGFloat
    public var weight: FontWeight
    public var italic: Bool
    public var kern: CGFloat
    public var alignment: TextAlign
    public var lineHeightMultiple: CGFloat
    public var paragraphSpacing: CGFloat
    public var paragraphSpacingBefore: CGFloat
    public var letterCase: LetterCase
    public var underlineStyle: Int
    public var color: ColorValue

    public init(fontName: String = "Helvetica Neue", size: CGFloat = 32,
                weight: FontWeight = .regular, italic: Bool = false,
                kern: CGFloat = 0, alignment: TextAlign = .left,
                lineHeightMultiple: CGFloat = 1, paragraphSpacing: CGFloat = 0,
                paragraphSpacingBefore: CGFloat = 0, letterCase: LetterCase = .none,
                underlineStyle: Int = 0, color: ColorValue = .black) {
        self.fontName = fontName
        self.size = size
        self.weight = weight
        self.italic = italic
        self.kern = kern
        self.alignment = alignment
        self.lineHeightMultiple = lineHeightMultiple
        self.paragraphSpacing = paragraphSpacing
        self.paragraphSpacingBefore = paragraphSpacingBefore
        self.letterCase = letterCase
        self.underlineStyle = underlineStyle
        self.color = color
    }

    public func scaled(by factor: CGFloat) -> ResolvedStyle {
        var out = self
        out.size *= factor
        out.kern *= factor
        out.paragraphSpacing *= factor
        out.paragraphSpacingBefore *= factor
        return out
    }
}

public enum FontWeight: String {
    case ultralight, thin, light, regular, medium, semibold, bold, heavy, black

    public var ctWeight: CGFloat {
        switch self {
        case .ultralight: return -0.8
        case .thin: return -0.6
        case .light: return -0.4
        case .regular: return 0
        case .medium: return 0.23
        case .semibold: return 0.3
        case .bold: return 0.4
        case .heavy: return 0.56
        case .black: return 0.62
        }
    }

    public init(_ string: String?) {
        guard let s = string?.lowercased().replacingOccurrences(of: " ", with: "") else {
            self = .regular; return
        }
        self = FontWeight(rawValue: s) ?? .regular
    }
}

/// The resolved stylesheet for a single slide: the result of the cascade.
public struct Stylesheet {
    public var styles: [StyleRole: ResolvedStyle] = [:]
    /// `header.strong`, `header.emphasis`: variants of one role inside another.
    public var overrides: [String: ResolvedStyle] = [:]

    public var contentInsets: EdgeInsets = EdgeInsets(top: 50, left: 50, bottom: 50, right: 50)
    public var footerInsets: EdgeInsets = EdgeInsets(top: 0, left: 50, bottom: 50, right: 50)
    public var tableMargin: CGFloat = 30
    public var tableSeparatorHeight: CGFloat = 1
    public var tableSeparatorColor: ColorValue = ColorValue(red: 0.5, green: 0.5, blue: 0.5, alpha: 0.4)

    public var unorderedListBullet = "•"
    public var quoteAuthorPrefix = "— "
    public var leadingIndentForUnorderedList: CGFloat = 45
    public var leadingIndentForOrderedList: CGFloat = 45
    public var extendedLeadingIndentForOrderedList: CGFloat = 70

    public var backgroundColor: ColorValue = .white
    public var backgroundGradient: BackgroundGradient?
    public var backgroundImage: URL?
    public var codeColors: [ColorValue] = []
    public var filterIdentifier: String?
    public var filterConfiguration: [String: Double] = [:]
    public var filterColor: ColorValue?

    /// The theme filter, ready to use, or `nil` when the theme declares none.
    public var imageFilter: ThemeImageFilter? {
        guard let raw = filterIdentifier,
              let identifier = ImageFilterIdentifier(loose: raw) else { return nil }
        return ThemeImageFilter(identifier: identifier,
                                configuration: filterConfiguration,
                                backgroundColor: backgroundColor,
                                tintColor: filterColor)
    }
    public var layoutIdentifier: String = "titillium"

    public init() {}

    public func style(_ role: StyleRole) -> ResolvedStyle {
        styles[role] ?? styles[.paragraph] ?? ResolvedStyle()
    }

    public func override(_ key: String) -> ResolvedStyle? { overrides[key] }
}
