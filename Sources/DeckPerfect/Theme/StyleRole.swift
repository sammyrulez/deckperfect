import Foundation

/// The typographic roles of a stylesheet.
/// They match the keys under `stylesheet.<group>.style` in a theme file.
public enum StyleRole: Hashable {
    case paragraph
    case header(Int)          // header1 … header6
    case emphasis
    case strong
    case footer
    case slideNumber
    case footnote
    case listItem
    case code
    case inlineCodeBlock
    case math
    case blockQuote
    case quoteAuthor
    case tableHeader
    case tableCell
    case presenterNotes
    case link

    /// The name of the matching JSON key.
    public var key: String {
        switch self {
        case .paragraph: return "paragraph"
        case .header(let level): return "header\(level)"
        case .emphasis: return "emphasis"
        case .strong: return "strong"
        case .footer: return "footer"
        case .slideNumber: return "slideNumber"
        case .footnote: return "footnote"
        case .listItem: return "listItem"
        case .code: return "code"
        case .inlineCodeBlock: return "inlineCodeBlock"
        case .math: return "math"
        case .blockQuote: return "blockQuote"
        case .quoteAuthor: return "quoteAuthor"
        case .tableHeader: return "tableHeader"
        case .tableCell: return "tableCell"
        case .presenterNotes: return "presenterNotes"
        case .link: return "link"
        }
    }

    /// The role to inherit from when a key is not declared in the theme.
    /// It mirrors the theme format, where e.g. `header2` inherits from `header1`.
    public var inheritsFrom: StyleRole? {
        switch self {
        case .paragraph: return nil
        case .header(let level): return level > 1 ? .header(level - 1) : .paragraph
        case .emphasis, .strong, .link: return .paragraph
        case .footer, .slideNumber, .footnote, .presenterNotes: return .paragraph
        case .listItem: return .paragraph
        case .code: return .paragraph
        case .inlineCodeBlock: return .code
        case .math: return .paragraph
        case .blockQuote: return .paragraph
        case .quoteAuthor: return .paragraph
        case .tableHeader: return .paragraph
        case .tableCell: return .paragraph
        }
    }

    public static let allHeaderLevels = (1...6).map { StyleRole.header($0) }
}
