import Foundation

/// Options that apply to the whole document.
public struct DeckOptions {
    public var title: String?
    public var language: String?
    public var themeName: String?
    public var themeVariant: Int?
    public var headersAsSlideDividers: [Int] = []   // `slide-dividers: #, ##`
    public var backgroundImage: ImageRef?
    public var logo: ImageRef?
    public var fitHeaderLevels: Set<Int> = []       // `fit-header: #, ##`
    public var paragraphsAsPresenterNotes = false
    public var imageCornerRadius: Double?
    public var aspectRatio: AspectRatio = .sixteenByNine

    public init() {}
}

public enum AspectRatio: String {
    case sixteenByNine = "16:9"
    case fourByThree = "4:3"

    /// The reference size, in points. The deck is laid out at a fixed size and
    /// then scaled.
    public var size: CGSize {
        switch self {
        case .sixteenByNine: return CGSize(width: 1280, height: 720)
        case .fourByThree: return CGSize(width: 1024, height: 768)
        }
    }

    public var is4by3: Bool { self == .fourByThree }
}

/// Options that apply per slide.
public struct SlideOptions {
    public var autoscale: Bool?
    public var uniformColumnScaling: Bool?
    public var buildLists: Bool?
    public var displaySlideNumber: Bool?
    public var displaySlideCount: Bool?
    public var hideFooter: Bool?
    public var footerText: String?
    public var backgroundColor: ColorValue?
    public var textColor: ColorValue?
    public var headerColor: ColorValue?
    public var headerVerticalAlignment: VerticalAlignment?
    public var defaultCodeLanguage: String?
    public var codeHighlightLines: Set<Int> = []
    public var codeBackground: ColorValue?
    public var codeFrame: CodeFrameStyle?
    public var graph: GraphOptions?
    public var plotGraph: GraphOptions?
    public var listBulletCharacter: String?
    public var quoteColor: ColorValue?
    public var linkColor: ColorValue?
    public var tableSeparatorColor: ColorValue?
    public var footnoteColor: ColorValue?
    /// For `--present` only: the transition this slide is entered with.
    public var slideTransition: SlideTransition?

    public init() {}

    /// Merge: the other set wins wherever it is defined.
    public func merging(_ other: SlideOptions) -> SlideOptions {
        var out = self
        if let v = other.autoscale { out.autoscale = v }
        if let v = other.uniformColumnScaling { out.uniformColumnScaling = v }
        if let v = other.buildLists { out.buildLists = v }
        if let v = other.displaySlideNumber { out.displaySlideNumber = v }
        if let v = other.displaySlideCount { out.displaySlideCount = v }
        if let v = other.hideFooter { out.hideFooter = v }
        if let v = other.footerText { out.footerText = v }
        if let v = other.backgroundColor { out.backgroundColor = v }
        if let v = other.textColor { out.textColor = v }
        if let v = other.headerColor { out.headerColor = v }
        if let v = other.headerVerticalAlignment { out.headerVerticalAlignment = v }
        if let v = other.defaultCodeLanguage { out.defaultCodeLanguage = v }
        if !other.codeHighlightLines.isEmpty { out.codeHighlightLines = other.codeHighlightLines }
        if let v = other.codeBackground { out.codeBackground = v }
        if let v = other.codeFrame { out.codeFrame = v }
        if let v = other.graph { out.graph = v }
        if let v = other.plotGraph { out.plotGraph = v }
        if let v = other.listBulletCharacter { out.listBulletCharacter = v }
        if let v = other.quoteColor { out.quoteColor = v }
        if let v = other.linkColor { out.linkColor = v }
        if let v = other.tableSeparatorColor { out.tableSeparatorColor = v }
        if let v = other.footnoteColor { out.footnoteColor = v }
        if let v = other.slideTransition { out.slideTransition = v }
        return out
    }
}

/// The frame around code blocks, from `code-background:`.
///
/// `box(theme)` draws a rounded panel with the background and the colours of
/// that highlight.js theme, `window(theme)` adds the macOS-style title bar with
/// the three dots, and `plain` removes the frame and goes back to the colours
/// of the presentation.
public enum CodeFrameStyle: Equatable {
    case plain
    case box(String)
    case window(String)

    /// The name of the highlight.js theme, when the form carries one.
    public var themeName: String? {
        switch self {
        case .plain: return nil
        case .box(let name), .window(let name): return name
        }
    }

    public var isWindow: Bool { if case .window = self { return true }; return false }

    /// Reads `box(github-dark)`, `window(nord)` or `plain`.
    public init?(declaration raw: String) {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if text == "plain" { self = .plain; return }
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else { return nil }
        let name = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        switch String(text[text.startIndex..<open]).trimmingCharacters(in: .whitespaces) {
        case "box": self = .box(name)
        case "window": self = .window(name)
        default: return nil
        }
    }
}

public enum VerticalAlignment: String {
    case top, center, bottom
}

/// Parses the directives, both document ones (`key: value`) and slide ones
/// (`[.key: value]`).
public struct CommandParser {
    public init() {}

    public struct Command {
        public var key: String
        public var value: String
    }

    /// Recognises `[.key: value]` or `[.key]`.
    public func slideCommand(in line: String) -> Command? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("[."), t.hasSuffix("]") else { return nil }
        let body = String(t.dropFirst(2).dropLast())
        if let colon = body.firstIndex(of: ":") {
            return Command(key: String(body[body.startIndex..<colon])
                                .trimmingCharacters(in: .whitespaces).lowercased(),
                           value: String(body[body.index(after: colon)...])
                                .trimmingCharacters(in: .whitespaces))
        }
        return Command(key: body.trimmingCharacters(in: .whitespaces).lowercased(), value: "")
    }

    /// Recognises `key: value` at the head of the document.
    public func documentCommand(in line: String) -> Command? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let colon = t.firstIndex(of: ":") else { return nil }
        let key = String(t[t.startIndex..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0 == "-" || $0 == " " }) else { return nil }
        guard DeckDirectives.isKnown(key) else { return nil }
        return Command(key: key, value: String(t[t.index(after: colon)...])
                                        .trimmingCharacters(in: .whitespaces))
    }

    /// The line has the shape of a directive but the key is not recognised.
    /// Returns the key, so the caller can skip it and report it instead of
    /// spilling the rest of the preamble into the slide.
    public func unknownDocumentCommandKey(in line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let colon = t.firstIndex(of: ":") else { return nil }
        let key = String(t[t.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, key.count <= 40,
              key.allSatisfy({ $0.isLowercase && $0.isLetter || $0 == "-" }),
              !DeckDirectives.isKnown(key.lowercased()) else { return nil }
        return key
    }

    public func boolean(_ value: String) -> Bool {
        ["true", "yes", "on", "1", ""].contains(value.lowercased())
    }

    /// `2-4, 7` → {2,3,4,7}
    public func lineRanges(_ value: String) -> Set<Int> {
        var out: Set<Int> = []
        for part in value.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespaces)
            if token.lowercased() == "all" || token.lowercased() == "none" { continue }
            if let dash = token.firstIndex(of: "-") {
                let lo = Int(token[token.startIndex..<dash].trimmingCharacters(in: .whitespaces)) ?? 0
                let hi = Int(token[token.index(after: dash)...].trimmingCharacters(in: .whitespaces)) ?? 0
                if lo > 0, hi >= lo { out.formUnion(lo...hi) }
            } else if let n = Int(token) {
                out.insert(n)
            }
        }
        return out
    }

    /// `#, ##` → {1, 2}
    public func headerLevels(_ value: String) -> Set<Int> {
        var out: Set<Int> = []
        for part in value.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespaces)
            let hashes = token.prefix { $0 == "#" }.count
            if hashes > 0 { out.insert(hashes) }
        }
        return out
    }
}

public enum DeckDirectives {
    public static let all: Set<String> = [
        "theme", "autoscale", "slidenumbers", "slide-numbers", "footer", "build-lists",
        "slide-transition", "slide-dividers", "header", "text", "background-color",
        "list", "code", "quote", "table", "link", "footnote", "math", "fit-header",
        "paragraphs-as-presenter-notes", "image-corner-radius", "title", "language",
        "slide-count", "aspect-ratio", "uniform-column-scaling", "default-code-language",
        "code-language", "background-image", "code-background", "graph", "plot-graph",
    ]

    /// Real directives that have no effect here because they only concern the
    /// presentation mode. They must be recognised all the same: an unrecognised
    /// directive stops the reading of the preamble, and everything after it —
    /// `theme:` included — would land in the slide as text.
    public static let accepted: Set<String> = [
        "pause-screen", "pause-screen-image", "pause-screen-text", "time-budget",
    ]

    public static func isKnown(_ key: String) -> Bool {
        all.contains(key) || accepted.contains(key)
    }
}
