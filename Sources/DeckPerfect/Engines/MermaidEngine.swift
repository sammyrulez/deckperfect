import Foundation
import CoreGraphics

/// The stroke Mermaid draws the shapes with.
///
/// `handDrawn` is the name Mermaid uses for the sketched stroke: it produces it
/// with rough.js, the same library Excalidraw draws with. It is not Excalidraw —
/// it is its look, obtained from the engine at hand.
public enum DiagramLook: String, Equatable {
    case classic
    case handDrawn

    /// The names accepted in the directive. «excalidraw» is an alias: it is what
    /// this stroke is called outside Mermaid.
    public init?(token: String) {
        switch token.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "") {
        case "classic", "default", "normal": self = .classic
        case "handdrawn", "hand", "sketch", "rough", "excalidraw": self = .handDrawn
        default: return nil
        }
    }
}

/// The options of `[.graph: #fff, #aaffff, #000, dark-mode(false)]`.
public struct GraphOptions: Equatable {
    /// Up to three base colours, in the order the directive lists them.
    public var colors: [ColorValue] = []
    public var darkMode: Bool?
    /// `look(hand-drawn)`: an extension of ours.
    public var look: DiagramLook?
    /// `font(Name)`: the typeface of the labels of the diagram.
    public var fontFamily: String?

    public init(colors: [ColorValue] = [], darkMode: Bool? = nil,
                look: DiagramLook? = nil, fontFamily: String? = nil) {
        self.colors = colors
        self.darkMode = darkMode
        self.look = look
        self.fontFamily = fontFamily
    }

    public var isEmpty: Bool {
        colors.isEmpty && darkMode == nil && look == nil && fontFamily == nil
    }

    /// Reads the list in the directive: comma-separated colours plus an optional
    /// `dark-mode(true|false)`.
    public init(declaration raw: String) {
        for piece in raw.split(separator: ",") {
            let token = piece.trimmingCharacters(in: .whitespaces)
            let lowered = token.lowercased()
            if lowered.hasPrefix("dark-mode") || lowered.hasPrefix("darkmode") {
                guard let open = lowered.firstIndex(of: "("), lowered.hasSuffix(")") else {
                    darkMode = true
                    continue
                }
                let value = lowered[lowered.index(after: open)..<lowered.index(before: lowered.endIndex)]
                darkMode = !["false", "no", "0", "off"].contains(
                    value.trimmingCharacters(in: .whitespaces))
                continue
            }
            if let argument = GraphOptions.argument(of: "look", in: token) {
                look = DiagramLook(token: argument.lowercased())
                continue
            }
            if let argument = GraphOptions.argument(of: "font", in: token) {
                fontFamily = argument.isEmpty ? nil : argument
                continue
            }
            // The stroke may also be named on its own: `[.graph: excalidraw]`.
            if let bare = DiagramLook(token: lowered) {
                look = bare
                continue
            }
            if let color = ColorValue(token), colors.count < 3 { colors.append(color) }
        }
    }

    /// `name(value)` → `value`, otherwise `nil`.
    static func argument(of name: String, in token: String) -> String? {
        let lowered = token.lowercased()
        guard lowered.hasPrefix(name + "("), token.hasSuffix(")") else { return nil }
        let start = token.index(token.startIndex, offsetBy: name.count + 1)
        return String(token[start..<token.index(before: token.endIndex)])
            .trimmingCharacters(in: .whitespaces)
    }
}

/// A drawing composed by an external engine: a PDF page and its natural size.
public struct VectorDrawing {
    public let pdf: Data
    public let size: CGSize
}

/// Composes Mermaid diagrams.
///
/// Mermaid measures text through the DOM, so a JavaScript interpreter is not
/// enough: it needs a real rendering engine. Here that is a `WKWebView` — see
/// `WebVectorizer`, which hands the diagram back already in vector form instead
/// of rasterised.
public final class MermaidEngine {
    public static let shared = MermaidEngine()

    /// The last error Mermaid reported, for the render warning.
    public private(set) var lastError: String?

    private var cache: [Key: VectorDrawing] = [:]

    private struct Key: Hashable {
        var definition: String
        var colors: [String]
        var darkMode: Bool?
        var palette: String
        var look: String
        var font: String
    }

    /// The typefaces that make the sketched stroke look genuinely sketched.
    /// The first installed one is taken: without one of these the diagram stays
    /// hand-drawn but typed.
    public static let handwritingFonts = [
        "Excalifont", "Virgil", "Comic Sans MS", "Bradley Hand",
        "Chalkboard SE", "Noteworthy", "Marker Felt",
    ]

    /// A stable seed derived from the text (FNV-1a): `hashValue` will not do, it
    /// changes at every start of the process.
    public static func seed(for definition: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in definition.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Int(hash % 2_147_483_647) + 1
    }

    /// The typeface to use for the labels, given what the slide asks for.
    public static func labelFont(look: DiagramLook?, requested: String?,
                          fallback: String?) -> String? {
        if let requested { return requested }
        guard look == .handDrawn else { return fallback }
        return handwritingFonts.first { FontResolver.shared.isInstalled($0) } ?? fallback
    }

    private init() {}

    public var isAvailable: Bool {
        EngineResources.url(for: .mermaid) != nil && WebVectorizer.shared.isAvailable
    }

    public var unavailableReason: String? {
        isAvailable ? nil : EngineResources.missingMessage(.mermaid, feature: "mermaid diagrams")
    }

    /// Composes a diagram. `nil` when the engine is missing or Mermaid rejects
    /// the definition — in the latter case `lastError` says why.
    public func diagram(for definition: String, options: GraphOptions,
                        background: ColorValue, textColor: ColorValue,
                        fontFamily: String?) -> VectorDrawing? {
        let look = options.look ?? .classic
        let font = MermaidEngine.labelFont(look: options.look,
                                           requested: options.fontFamily,
                                           fallback: fontFamily)
        let key = Key(definition: definition,
                      colors: options.colors.map(\.hexString),
                      darkMode: options.darkMode,
                      palette: background.hexString + textColor.hexString,
                      look: look.rawValue, font: font ?? "")
        if let cached = cache[key] { return cached }
        guard isAvailable else { return nil }

        // Without `[.graph:]` the colours are derived from the palette of the
        // slide: a diagram should look like the deck it sits in, not like the
        // stock Mermaid theme.
        func tint(_ amount: CGFloat) -> String {
            background.blended(with: textColor, amount: amount).hexString
        }
        var variables: [String: Any] = [
            "background": background.hexString,
            "darkMode": options.darkMode ?? !background.isLight,
            "primaryColor": tint(0.14),
            "secondaryColor": tint(0.22),
            "tertiaryColor": tint(0.08),
            "primaryBorderColor": tint(0.45),
            "secondaryBorderColor": tint(0.45),
            "tertiaryBorderColor": tint(0.45),
            "lineColor": tint(0.55),
            "primaryTextColor": textColor.hexString,
            "secondaryTextColor": textColor.hexString,
            "tertiaryTextColor": textColor.hexString,
            "textColor": textColor.hexString,
            "mainBkg": tint(0.14),
            "nodeBorder": tint(0.45),
            "titleColor": textColor.hexString,
            // The labels on the edges have a background of their own: it must be
            // the one of the slide, or a jarring rectangle shows up.
            "edgeLabelBackground": background.hexString,
        ]
        // The three base colours of the directive are the three base colours of Mermaid.
        let names = ["primaryColor", "secondaryColor", "tertiaryColor"]
        for (index, color) in options.colors.prefix(3).enumerated() {
            variables[names[index]] = color.hexString
            if index == 0 { variables["mainBkg"] = color.hexString }
        }
        if let font { variables["fontFamily"] = font }

        // The seed cannot be left at its default: in rough.js zero means «no
        // seed», and the stroke comes out different at every render — the same
        // deck rendered twice would give two different PDFs. Deriving it from the
        // definition makes it stable, and different from diagram to diagram.
        // The stroke is honoured by the node diagrams (flowchart, state, class,
        // block); sequence, gantt and pie draw crisp regardless.
        let config: [String: Any] = ["look": look.rawValue,
                                     "handDrawnSeed": MermaidEngine.seed(for: definition)]

        guard let page = WebVectorizer.shared.mermaid(
            definition: definition, variables: variables, config: config,
            background: background) else {
            lastError = WebVectorizer.shared.lastError
            return nil
        }
        let drawing = VectorDrawing(pdf: page.pdf, size: page.size)
        cache[key] = drawing
        return drawing
    }
}
