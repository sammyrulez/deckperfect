import Foundation
import CoreGraphics

/// A spacing rule between two adjacent nodes.
///
/// The distance is expressed between the **baseline** of the last line of the
/// preceding node and the **cap-height** of the first line of the following
/// one, and the constant is a multiplier of the font size of the node that
/// follows.
public struct SpacingRule {
    public var from: NodeKind?
    public var to: NodeKind?
    public var multiplier: CGFloat

    public init(from: NodeKind?, to: NodeKind?, multiplier: CGFloat) {
        self.from = from
        self.to = to
        self.multiplier = multiplier
    }

    func matches(_ a: NodeKind, _ b: NodeKind) -> Bool {
        (from == nil || SpacingRule.same(from!, a)) && (to == nil || SpacingRule.same(to!, b))
    }

    /// `header(_)` acts as a wildcard for every header level.
    static func same(_ pattern: NodeKind, _ value: NodeKind) -> Bool {
        if case .header(let p) = pattern, case .header(let v) = value {
            return p == 0 || p == v
        }
        return pattern == value
    }

    /// Specificity: the rules with both sides constrained win.
    var specificity: Int {
        var score = 0
        if let from { score += 2; if case .header(let l) = from, l > 0 { score += 1 } }
        if let to { score += 2; if case .header(let l) = to, l > 0 { score += 1 } }
        return score
    }
}

/// The three layouts are implemented in code, not in the themes:
/// identifier → rule provider.
public enum LayoutTypeIdentifier: String {
    case titillium
    case centeredLayout
    case leftAlignedLayout

    public var provider: LayoutDescriptorsProvider {
        switch self {
        case .titillium: return TitilliumLayoutProvider()
        case .centeredLayout: return CenteredLayoutProvider()
        case .leftAlignedLayout: return LeftAlignedLayoutProvider()
        }
    }

    public init(identifier: String?) {
        self = LayoutTypeIdentifier(rawValue: identifier ?? "titillium") ?? .titillium
    }
}

public protocol LayoutDescriptorsProvider {
    var rules: [SpacingRule] { get }
    /// The horizontal alignment the layout forces, when it does.
    var forcedAlignment: TextAlign? { get }
    /// The layout centres the content vertically when it can.
    var prefersVerticalCentering: Bool { get }
}

public extension LayoutDescriptorsProvider {
    func spacing(from a: SlideNode, to b: SlideNode) -> CGFloat {
        let candidates = rules.filter { $0.matches(a.kind, b.kind) }
        let best = candidates.max { $0.specificity < $1.specificity }
        let multiplier = best?.multiplier ?? 0.80
        let gap = multiplier * b.referenceFontSize
        // The constant scales with the node that follows: under a much larger
        // header (a 90 pt title over a 20 pt small-caps label) that leaves less
        // room than the descenders of the title, and the two collide. Between
        // headers the gap never drops below a quarter of the size above.
        if case .header = a.kind, case .header = b.kind {
            return max(gap, 0.25 * a.referenceFontSize)
        }
        return gap
    }
}

/// The shared rules: the base all three layouts start from.
enum BaseSpacing {
    static let rules: [SpacingRule] = [
        // header → header: the levels tighten up against each other
        SpacingRule(from: .header(0), to: .header(0), multiplier: 0.42),
        // header → body
        SpacingRule(from: .header(0), to: .paragraph, multiplier: 1.05),
        SpacingRule(from: .header(0), to: .list, multiplier: 1.00),
        SpacingRule(from: .header(0), to: .code, multiplier: 1.45),
        SpacingRule(from: .header(0), to: .table, multiplier: 1.35),
        SpacingRule(from: .header(0), to: .quote, multiplier: 0.95),
        SpacingRule(from: .header(0), to: .image, multiplier: 1.20),
        // body → body
        SpacingRule(from: .paragraph, to: .paragraph, multiplier: 0.88),
        SpacingRule(from: .paragraph, to: .list, multiplier: 0.78),
        SpacingRule(from: .list, to: .paragraph, multiplier: 0.95),
        SpacingRule(from: .list, to: .list, multiplier: 0.70),
        // code: it breathes more
        SpacingRule(from: nil, to: .code, multiplier: 1.30),
        SpacingRule(from: .code, to: nil, multiplier: 1.10),
        // quotes
        SpacingRule(from: .quote, to: .quoteAuthor, multiplier: 1.35),
        SpacingRule(from: .quoteAuthor, to: nil, multiplier: 1.10),
        // tables, rules, images
        SpacingRule(from: nil, to: .table, multiplier: 1.20),
        SpacingRule(from: .table, to: nil, multiplier: 1.05),
        SpacingRule(from: nil, to: .rule, multiplier: 1.20),
        SpacingRule(from: .rule, to: nil, multiplier: 1.20),
        SpacingRule(from: nil, to: .image, multiplier: 0.95),
        SpacingRule(from: .image, to: nil, multiplier: 0.95),
        // notes
        SpacingRule(from: nil, to: .footnote, multiplier: 1.30),
        SpacingRule(from: .footnote, to: .footnote, multiplier: 0.55),
    ]
}

public struct TitilliumLayoutProvider: LayoutDescriptorsProvider {
    public init() {}
    public var rules: [SpacingRule] { BaseSpacing.rules }
    public var forcedAlignment: TextAlign? { nil }
    public var prefersVerticalCentering: Bool { true }
}

public struct CenteredLayoutProvider: LayoutDescriptorsProvider {
    public init() {}
    public var rules: [SpacingRule] {
        BaseSpacing.rules + [
            SpacingRule(from: .header(0), to: .paragraph, multiplier: 1.20),
        ]
    }
    public var forcedAlignment: TextAlign? { .center }
    public var prefersVerticalCentering: Bool { true }
}

public struct LeftAlignedLayoutProvider: LayoutDescriptorsProvider {
    public init() {}
    public var rules: [SpacingRule] { BaseSpacing.rules }
    public var forcedAlignment: TextAlign? { .left }
    public var prefersVerticalCentering: Bool { false }
}
