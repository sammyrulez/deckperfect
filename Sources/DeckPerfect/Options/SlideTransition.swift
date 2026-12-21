import Foundation
import CoreGraphics

/// The slide-to-slide transitions the projector mode knows how to play.
///
/// There are nine of them: five chosen because they cover the real need — that
/// the presentation does not slam from one slide to the next — and the four
/// effects Deckset added later (`doorway`, `cube`, `crossZoom`, `dots`), which
/// only play when advancing. The other named transitions do not disappear: they
/// are read, reported and rendered as `fade`, so that an existing deck keeps
/// presenting.
public enum TransitionKind: Equatable {
    case none
    case fade
    case fadeThroughColor
    case zoom
    case push
    case reveal
    case doorway
    case cube
    case crossZoom
    case dots
}

/// The sense of a sliding animation. `rightToLeft` means the content moves
/// leftwards: the new slide comes in from the right, which is the natural
/// direction of moving forward.
public enum TransitionDirection: Equatable {
    case leftToRight
    case rightToLeft
    case topToBottom
    case bottomToTop

    public var opposite: TransitionDirection {
        switch self {
        case .leftToRight: return .rightToLeft
        case .rightToLeft: return .leftToRight
        case .topToBottom: return .bottomToTop
        case .bottomToTop: return .topToBottom
        }
    }
}

/// A resolved transition: what to play, for how long and in which direction.
public struct SlideTransition: Equatable {
    public var kind: TransitionKind
    public var duration: Double
    /// The *declared* direction. The sense of navigation lives in `isBackward`,
    /// and whoever animates reads `effectiveDirection`.
    public var direction: TransitionDirection
    /// For `fadeThroughColor` only; black unless the directive says otherwise.
    public var color: ColorValue

    /// True when moving backwards: the same transition, run the other way.
    public var isBackward = false

    /// The duration used when the directive does not declare one.
    public static let defaultDuration = 0.3

    /// No transition: the slide simply changes.
    public static let none = SlideTransition(kind: .none, duration: 0)

    public init(kind: TransitionKind,
                duration: Double = SlideTransition.defaultDuration,
                direction: TransitionDirection = .rightToLeft,
                color: ColorValue = ColorValue(red: 0, green: 0, blue: 0),
                isBackward: Bool = false) {
        self.kind = kind
        self.duration = duration
        self.direction = direction
        self.color = color
        self.isBackward = isBackward
    }

    /// The same transition, walked backwards.
    public var reversed: SlideTransition {
        var out = self
        out.isBackward.toggle()
        return out
    }

    /// The direction to actually play, sense of navigation included.
    public var effectiveDirection: TransitionDirection {
        isBackward ? direction.opposite : direction
    }

    /// False when there is nothing to animate: either it is not a transition,
    /// or it lasts zero.
    public var isAnimated: Bool { kind != .none && duration > 0 }

    /// True for the effects that only play when advancing by one slide: going
    /// back, or jumping, the slide simply changes. That is how Deckset does it.
    public var forwardOnly: Bool {
        [.doorway, .cube, .crossZoom, .dots].contains(kind)
    }

    // MARK: - Geometry of the animation

    /// True for the transitions that slide the slide along an axis.
    public var slides: Bool { kind == .push || kind == .reveal }

    /// Where the incoming slide starts from, in fractions of a slide: `(1, 0)`
    /// means «one width to the right». The coordinates are CoreGraphics ones,
    /// with y growing upwards.
    ///
    /// In `reveal` the new slide does not move: it sits still underneath the old
    /// one, which slides away and uncovers it.
    public var incomingOffset: CGVector {
        guard kind == .push else { return CGVector(dx: 0, dy: 0) }
        return SlideTransition.unitVector(for: effectiveDirection)
    }

    /// Where the outgoing slide ends up: on the opposite side, again in
    /// fractions of a slide. In `fade`, `zoom` and `fadeThroughColor` it does
    /// not move at all.
    public var outgoingOffset: CGVector {
        guard slides else { return CGVector(dx: 0, dy: 0) }
        let v = SlideTransition.unitVector(for: effectiveDirection)
        return CGVector(dx: -v.dx, dy: -v.dy)
    }

    /// The scale the incoming slide starts from in `zoom`: going forward it
    /// comes from behind and grows, going back it comes from the front and
    /// settles in.
    public var zoomStartScale: CGFloat { isBackward ? 1.15 : 0.85 }

    /// The sense of the movement: `rightToLeft` brings the slide in from the right.
    private static func unitVector(for direction: TransitionDirection) -> CGVector {
        switch direction {
        case .rightToLeft: return CGVector(dx: 1, dy: 0)
        case .leftToRight: return CGVector(dx: -1, dy: 0)
        case .bottomToTop: return CGVector(dx: 0, dy: -1)
        case .topToBottom: return CGVector(dx: 0, dy: 1)
        }
    }

    // MARK: - Reading the directive

    /// The result of the reading: a transition that is always usable and, when
    /// something could not be honoured to the letter, the reason why.
    public struct Parsed {
        public var transition: SlideTransition
        public var warning: String?
    }

    /// The named transitions that become `fade` here.
    private static let substituted: [String: String] = [
        "move": "move", "wipe": "wipe", "wipefromcenter": "wipeFromCenter",
        "barndoor": "barnDoor", "doors": "barnDoor", "flip": "flip",
        "iris": "iris", "spotlight": "spotlight",
    ]

    /// Reads the value of `slide-transition:` / `[.slide-transition:]`.
    ///
    /// Grammar: a name, optionally followed by comma-separated arguments in
    /// parentheses — a number is the duration in seconds, a keyword is the
    /// direction, a colour is the one for `fadeThroughColor`. Boolean values are
    /// honoured in full: true turns on the default `fade`.
    public static func parse(_ declaration: String) -> Parsed {
        let text = declaration.trimmingCharacters(in: .whitespaces)
        let lowered = text.lowercased()

        if ["", "true", "yes", "on", "1"].contains(lowered) {
            return Parsed(transition: SlideTransition(kind: .fade), warning: nil)
        }
        if ["false", "no", "off", "0", "none"].contains(lowered) {
            return Parsed(transition: .none, warning: nil)
        }

        // `name` or `name(arg, arg)`.
        var name = lowered
        var arguments: [String] = []
        if let open = lowered.firstIndex(of: "("), lowered.hasSuffix(")") {
            name = String(lowered[lowered.startIndex..<open]).trimmingCharacters(in: .whitespaces)
            let inner = lowered[lowered.index(after: open)..<lowered.index(before: lowered.endIndex)]
            arguments = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        var warning: String?
        let kind: TransitionKind
        switch name {
        case "fade": kind = .fade
        case "fadethroughcolor", "fade-through-color": kind = .fadeThroughColor
        case "zoom": kind = .zoom
        case "push": kind = .push
        case "reveal": kind = .reveal
        case "doorway": kind = .doorway
        case "cube": kind = .cube
        case "crosszoom", "cross-zoom": kind = .crossZoom
        case "dots": kind = .dots
        default:
            if let original = substituted[name] {
                kind = .fade
                warning = "transition «\(original)» is not implemented: rendered as fade"
            } else {
                return Parsed(transition: .none,
                              warning: "unknown transition: «\(text)» — no transition")
            }
        }

        var transition = SlideTransition(kind: kind)
        for argument in arguments where !argument.isEmpty {
            if let seconds = Double(argument) {
                transition.duration = max(seconds, 0)
            } else if let direction = SlideTransition.direction(named: argument) {
                transition.direction = direction
            } else if let color = ColorValue(css: argument) {
                transition.color = color
            } else {
                warning = warning ?? "unrecognised argument in «\(text)»: «\(argument)»"
            }
        }
        if transition.forwardOnly && transition.duration <= 0 {
            transition.duration = defaultDuration
            warning = warning ?? "«\(text)»: the duration must be greater than zero — using \(defaultDuration)"
        }
        return Parsed(transition: transition, warning: warning)
    }

    /// `horizontal` and `vertical` take the sense of moving forward; the other
    /// names say the direction outright.
    private static func direction(named raw: String) -> TransitionDirection? {
        switch raw.replacingOccurrences(of: "-", with: "") {
        case "horizontal", "righttoleft": return .rightToLeft
        case "vertical", "bottomtotop": return .bottomToTop
        case "lefttoright": return .leftToRight
        case "toptobottom": return .topToBottom
        default: return nil
        }
    }
}
