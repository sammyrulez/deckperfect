import Foundation

/// A reference to an image as it appears in the Markdown, with the modifiers
/// encoded in the alternative text: `![left, fit, filtered](a.jpg)`.
public struct ImageRef: Equatable {
    public enum Placement: String, Equatable {
        case background   // default: the image fills the slide
        case left         // split: image on the left, content on the right
        case right        // split: image on the right, content on the left
        case inline       // flows along with the text
    }

    public var url: String
    public var alt: String
    public var placement: Placement
    public var fit: Bool            // `fit`: contain instead of fill
    public var filtered: Bool       // `filtered`: apply the theme filter
    public var original: Bool       // `original`: no filter, even if the theme asks for one
    public var scalePercent: Double?
    public var opacity: Double?     // `alpha(0.6)`
    public var cornerRadius: Double?  // `corner-radius(24)`
    /// `bn`, `vivid`, `saturation(0.6)`, `vignette(-0.5)`, …
    public var modifiers = ImageModifiers()

    public init(url: String, alt: String) {
        self.url = url
        self.alt = alt
        self.placement = .background
        self.fit = false
        self.filtered = false
        self.original = false
        self.scalePercent = nil
        self.cornerRadius = nil

        var textParts: [String] = []
        var explicitAlt: String?
        for token in ImageRef.tokenize(alt) {
            let lowercased = token.lowercased()
            // The `name(value)` form.
            if let open = lowercased.firstIndex(of: "("), lowercased.hasSuffix(")") {
                let name = String(lowercased[lowercased.startIndex..<open])
                let body = String(lowercased[lowercased.index(after: open)..<lowercased.index(before: lowercased.endIndex)])
                if apply(function: name, body: body, original: token,
                         explicitAlt: &explicitAlt) { continue }
            }
            switch lowercased {
            case "left": placement = .left
            case "right": placement = .right
            case "inline": placement = .inline
            case "fit": fit = true
            case "fill": fit = false
            case "filtered": filtered = true
            case "original": original = true
            case "bn", "bw": modifiers.preset = .blackAndWhite
            case "vivid": modifiers.preset = .vivid
            case "noir": modifiers.preset = .noir
            case "chrome": modifiers.preset = .chrome
            case "fade": modifiers.preset = .fade
            case "informative", "decorative": break
            default:
                if lowercased.hasSuffix("%"), let value = Double(lowercased.dropLast()) {
                    scalePercent = value
                } else if !token.isEmpty {
                    textParts.append(token)
                }
            }
        }
        // Whatever is left really is alternative text.
        self.alt = explicitAlt ?? textParts.joined(separator: " ")
    }

    private mutating func apply(function name: String, body: String, original token: String,
                                explicitAlt: inout String?) -> Bool {
        if name == "alt" {
            // `alt(...)` carries the explicit alternative text, with its original casing.
            if let open = token.firstIndex(of: "(") {
                explicitAlt = String(token[token.index(after: open)..<token.index(before: token.endIndex)])
            }
            return true
        }
        guard let value = Double(body) else { return false }
        switch name {
        case "saturation": modifiers.saturation = value
        case "blur": modifiers.blur = value
        case "contrast": modifiers.contrast = value
        case "brightness": modifiers.brightness = value
        case "exposure": modifiers.exposure = value
        case "vignette": modifiers.vignette = value
        case "sepia": modifiers.sepia = value
        case "sharpen": modifiers.sharpen = value
        case "alpha": opacity = value
        case "corner-radius", "cornerradius": cornerRadius = value
        case "scale": scalePercent = value * 100
        default: return false
        }
        return true
    }

    /// Modifiers are separated by spaces or commas, but the parentheses of
    /// `alt(two words)` and `vignette(-0.5)` must not be split.
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var depth = 0
        for character in text {
            switch character {
            case "(": depth += 1; current.append(character)
            case ")": depth = max(0, depth - 1); current.append(character)
            case " ", ",", "\t":
                if depth > 0 { current.append(character) }
                else if !current.isEmpty { tokens.append(current); current = "" }
            default: current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// An inline or sized image cannot act as a background.
    public var isForeground: Bool { placement == .inline }
    public var isSplit: Bool { placement == .left || placement == .right }
}

public indirect enum Inline: Equatable {
    case text(String)
    case strong([Inline])
    case emphasis([Inline])
    case strikethrough([Inline])
    case code(String)
    case link(children: [Inline], url: String)
    case image(ImageRef)
    case footnoteReference(String)
    case lineBreak
    /// `$$x$$` inside a paragraph: a formula that follows the surrounding text.
    case math(String)
    /// `<a name="x"/>`: a destination another slide can point at.
    /// It produces no text, only a landing point in the PDF.
    case anchor(String)

    /// Plain text, for alt text and rough measurements.
    public var plainText: String {
        switch self {
        case .text(let s): return s
        case .code(let s): return s
        case .strong(let c), .emphasis(let c), .strikethrough(let c): return c.plainText
        case .link(let c, _): return c.plainText
        case .image(let r): return r.alt
        case .footnoteReference(let n): return n
        case .lineBreak: return "\n"
        case .math(let tex): return tex
        case .anchor: return ""
        }
    }
}

public extension Array where Element == Inline {
    var plainText: String { map(\.plainText).joined() }

    var isEffectivelyEmpty: Bool {
        plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !contains { if case .image = $0 { return true } else { return false } }
    }

    /// The names of the declared anchors, in order.
    var anchors: [String] {
        var out: [String] = []
        func walk(_ items: [Inline]) {
            for item in items {
                switch item {
                case .anchor(let name): out.append(name)
                case .strong(let c), .emphasis(let c), .strikethrough(let c): walk(c)
                case .link(let c, _): walk(c)
                default: break
                }
            }
        }
        walk(self)
        return out
    }

    /// The images it contains, in order.
    var images: [ImageRef] {
        var out: [ImageRef] = []
        func walk(_ items: [Inline]) {
            for item in items {
                switch item {
                case .image(let ref): out.append(ref)
                case .strong(let c), .emphasis(let c), .strikethrough(let c): walk(c)
                case .link(let c, _): walk(c)
                default: break
                }
            }
        }
        walk(self)
        return out
    }
}
