import Foundation

public struct ListItem: Equatable {
    public var content: [Inline]
    public var level: Int          // 0 = top level
    public var ordered: Bool
    public var number: Int         // source number, for ordered lists
    /// An item a build step has not revealed yet: it is laid out like the
    /// others but drawn transparent. The parser never sets it.
    public var isHidden: Bool
    public init(content: [Inline], level: Int, ordered: Bool, number: Int, isHidden: Bool = false) {
        self.content = content
        self.level = level
        self.ordered = ordered
        self.number = number
        self.isHidden = isHidden
    }
}

public struct ListBlock: Equatable {
    public var items: [ListItem]
    public var ordered: Bool
    public init(items: [ListItem], ordered: Bool) {
        self.items = items
        self.ordered = ordered
    }
}

public enum TableAlignment: Equatable {
    case left, center, right
}

public struct TableBlock: Equatable {
    public var header: [[Inline]]
    public var rows: [[[Inline]]]
    public var alignments: [TableAlignment]
    public init(header: [[Inline]], rows: [[[Inline]]], alignments: [TableAlignment]) {
        self.header = header
        self.rows = rows
        self.alignments = alignments
    }
}

public struct CodeBlock: Equatable {
    public var language: String?
    public var lines: [String]
    public var showsLineNumbers: Bool
    /// The lines (1-based) to highlight; the others are dimmed.
    public var highlightedLines: Set<Int>
    /// The sequence of highlight steps for *this* block, from the
    /// `[.code-highlight:]` directives that precede it. Empty when none does;
    /// the static state is `highlightSteps.last ?? highlightedLines`.
    public var highlightSteps: [Set<Int>]
    /// Window title, from `[.title: …]` in the fence metadata.
    public var title: String?
    public init(language: String?, lines: [String], showsLineNumbers: Bool = false,
                highlightedLines: Set<Int> = [], highlightSteps: [Set<Int>] = [],
                title: String? = nil) {
        self.language = language
        self.lines = lines
        self.showsLineNumbers = showsLineNumbers
        self.highlightedLines = highlightedLines
        self.highlightSteps = highlightSteps
        self.title = title
    }
}

public struct QuoteBlock: Equatable {
    public var content: [Inline]
    public var author: [Inline]?
    public init(content: [Inline], author: [Inline]?) {
        self.content = content
        self.author = author
    }
}

public struct FootnoteBlock: Equatable {
    public var name: String
    public var content: [Inline]
    public init(name: String, content: [Inline]) {
        self.name = name
        self.content = content
    }
}

/// A drawing handed to an external engine: the definition exactly as written
/// inside the fence, plus the optional description for the accessible export.
public struct DiagramBlock: Equatable {
    public var definition: String
    /// `[.description:]` or `[.desc:]`: alternative text for the accessible export.
    public var description: String?
    public init(definition: String, description: String? = nil) {
        self.definition = definition
        self.description = description
    }
}

public indirect enum Block: Equatable {
    case header(level: Int, fit: Bool, content: [Inline])
    case paragraph([Inline])
    case list(ListBlock)
    case code(CodeBlock)
    case quote(QuoteBlock)
    case table(TableBlock)
    case rule
    case image(ImageRef)
    case footnote(FootnoteBlock)
    case math(String)
    case mermaid(DiagramBlock)
    case plot(DiagramBlock)
    /// A ```` ```qr ```` fence: `definition` is the text to encode, already
    /// trimmed, and may be empty or invalid — the slide then shows why.
    case qr(DiagramBlock)
    case presenterNote([Inline])
    case columnBreak
    case endColumns

    /// Every inline group the block contains, to collect anchors and links.
    public var inlines: [[Inline]] {
        switch self {
        case .header(_, _, let c): return [c]
        case .paragraph(let c), .presenterNote(let c): return [c]
        case .list(let list): return list.items.map(\.content)
        case .quote(let quote): return [quote.content, quote.author ?? []]
        case .table(let table): return table.header + table.rows.flatMap { $0 }
        case .footnote(let note): return [note.content]
        case .code, .math, .mermaid, .plot, .qr, .rule, .image, .columnBreak, .endColumns:
            return []
        }
    }

    /// The main typographic role of the block, used by the spacing rules.
    public var role: StyleRole {
        switch self {
        case .header(let level, _, _): return .header(min(max(level, 1), 6))
        case .paragraph: return .paragraph
        case .list: return .listItem
        case .code: return .code
        case .quote: return .blockQuote
        case .table: return .tableCell
        case .rule: return .paragraph
        case .math: return .paragraph
        case .mermaid, .plot, .qr: return .paragraph
        case .image: return .paragraph
        case .footnote: return .footnote
        case .presenterNote: return .presenterNotes
        case .columnBreak, .endColumns: return .paragraph
        }
    }
}
