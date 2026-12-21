import Foundation

/// The six booleans that select the stylesheet group.
public struct SlideAttributes: Hashable {
    public var onlyHeaders: Bool
    public var onlyQuote: Bool
    public var hasLeftImage: Bool
    public var hasRightImage: Bool
    public var hasFooter: Bool
    public var is4by3: Bool

    public init(onlyHeaders: Bool = false, onlyQuote: Bool = false,
                hasLeftImage: Bool = false, hasRightImage: Bool = false,
                hasFooter: Bool = false, is4by3: Bool = false) {
        self.onlyHeaders = onlyHeaders
        self.onlyQuote = onlyQuote
        self.hasLeftImage = hasLeftImage
        self.hasRightImage = hasRightImage
        self.hasFooter = hasFooter
        self.is4by3 = is4by3
    }

    public var isSplit: Bool { hasLeftImage || hasRightImage }

    /// The active group keys, from the least to the most specific.
    /// The order is the order in which the cascade is applied.
    public var groupKeys: [String] {
        var keys = ["base"]
        if is4by3 { keys.append("4-by-3") }
        if hasFooter { keys.append("has-footer") }
        if isSplit { keys.append("split") }
        if onlyHeaders { keys.append("only-header") }
        if onlyQuote { keys.append("only-quote") }
        if isSplit && onlyHeaders { keys.append("split.only-header") }
        if isSplit && onlyQuote { keys.append("split.only-quote") }
        return keys
    }
}

/// Foreground content is a sequence of groups: full-width blocks, or a set
/// of columns introduced by `[.column]`.
public enum ContentGroup {
    case full([Block])
    case columns([[Block]])

    public var blocks: [Block] {
        switch self {
        case .full(let blocks): return blocks
        case .columns(let columns): return columns.flatMap { $0 }
        }
    }

    public var isEmpty: Bool { blocks.isEmpty }
}

public struct Slide {
    /// Content groups, in layout order.
    public var groups: [ContentGroup] = []
    /// Background and split images.
    public var backgroundImages: [ImageRef]
    public var splitImages: [ImageRef]
    public var footnotes: [FootnoteBlock]
    public var presenterNotes: [[Inline]]
    public var options: SlideOptions
    /// 1-based index within the deck.
    public var index: Int = 1

    /// Every foreground block, flattened.
    public var foreground: [Block] { groups.flatMap(\.blocks) }

    /// The `<a name="x"/>` anchors declared on the slide: the names a
    /// `[text](#x)` link can point at.
    public var anchors: [String] {
        var out = foreground.flatMap(\.inlines).flatMap(\.anchors)
        out += footnotes.flatMap { $0.content.anchors }
        return out
    }

    public init(groups: [ContentGroup] = [], backgroundImages: [ImageRef] = [],
                splitImages: [ImageRef] = [], footnotes: [FootnoteBlock] = [],
                presenterNotes: [[Inline]] = [], options: SlideOptions = SlideOptions()) {
        self.groups = groups
        self.backgroundImages = backgroundImages
        self.splitImages = splitImages
        self.footnotes = footnotes
        self.presenterNotes = presenterNotes
        self.options = options
    }

    /// The blocks that count when deciding `onlyHeaders` / `onlyQuote`:
    /// horizontal rules and inline images do not count as content, and
    /// neither does a paragraph that only declares an anchor.
    private var significantForeground: [Block] {
        foreground.filter {
            switch $0 {
            case .rule, .presenterNote, .columnBreak: return false
            case .paragraph(let content): return !content.isEffectivelyEmpty
            default: return true
            }
        }
    }

    public var hasOnlyHeaders: Bool {
        let blocks = significantForeground
        guard !blocks.isEmpty else { return false }
        return blocks.allSatisfy { if case .header = $0 { return true } else { return false } }
    }

    public var hasOnlyQuote: Bool {
        let blocks = significantForeground
        guard !blocks.isEmpty else { return false }
        return blocks.allSatisfy { if case .quote = $0 { return true } else { return false } }
    }

    public var hasLeftImage: Bool { splitImages.contains { $0.placement == .left } }
    public var hasRightImage: Bool { splitImages.contains { $0.placement == .right } }

    public func attributes(deck: DeckOptions, hasFooter: Bool) -> SlideAttributes {
        SlideAttributes(onlyHeaders: hasOnlyHeaders,
                        onlyQuote: hasOnlyQuote,
                        hasLeftImage: hasLeftImage,
                        hasRightImage: hasRightImage,
                        hasFooter: hasFooter,
                        is4by3: deck.aspectRatio.is4by3)
    }

    public var isEmpty: Bool {
        foreground.isEmpty && backgroundImages.isEmpty && splitImages.isEmpty
    }

    /// Appends a block to the last full-width group, creating it if needed.
    mutating func appendFull(_ block: Block) {
        if case .full(var blocks)? = groups.last {
            blocks.append(block)
            groups[groups.count - 1] = .full(blocks)
        } else {
            groups.append(.full([block]))
        }
    }

    /// Opens a new column, starting a column group if necessary.
    mutating func openColumn() {
        if case .columns(var columns)? = groups.last {
            columns.append([])
            groups[groups.count - 1] = .columns(columns)
        } else {
            groups.append(.columns([[]]))
        }
    }

    mutating func appendToColumn(_ block: Block) {
        guard case .columns(var columns)? = groups.last, !columns.isEmpty else {
            appendFull(block)
            return
        }
        columns[columns.count - 1].append(block)
        groups[groups.count - 1] = .columns(columns)
    }

    mutating func closeColumns() {
        if case .columns? = groups.last { groups.append(.full([])) }
    }

    mutating func pruneEmptyGroups() {
        groups = groups.compactMap { group in
            switch group {
            case .full(let blocks): return blocks.isEmpty ? nil : .full(blocks)
            case .columns(let columns):
                let kept = columns.filter { !$0.isEmpty }
                return kept.isEmpty ? nil : .columns(kept)
            }
        }
    }
}

/// The positions of the leading metadata, as 0-based line indices of the
/// comment-stripped source — which keeps one line per line of the file.
public struct DeckPreamble: Equatable {
    /// The plain `theme:` commands, in order.
    public var plainThemeLines: [Int] = []
    /// The top-level `theme:` keys of the YAML frontmatter, in order.
    public var yamlThemeLines: [Int] = []
    /// From the opening to the closing `---` of the frontmatter.
    public var frontmatter: ClosedRange<Int>?
    /// The first line after the leading metadata.
    public var end = 0

    public init() {}
}

public struct SlideDeck {
    public var slides: [Slide]
    public var options: DeckOptions
    public var baseURL: URL
    /// Warnings collected while parsing (unrecognised directives, …).
    public var warnings: [String]
    /// Warnings that only concern `--present`. They are kept apart because on
    /// the PDF path they would be noise — a page has no transitions — and with
    /// `--strict` they would fail a render over a directive the PDF does not
    /// use anyway.
    public var presentationWarnings: [String]
    /// Where the leading metadata sits in the source: what a rewrite of the
    /// theme directive needs to edit the right line.
    public var preamble = DeckPreamble()

    public init(slides: [Slide], options: DeckOptions, baseURL: URL,
                warnings: [String] = [], presentationWarnings: [String] = []) {
        self.slides = slides
        self.options = options
        self.baseURL = baseURL
        self.warnings = warnings
        self.presentationWarnings = presentationWarnings
    }
}
