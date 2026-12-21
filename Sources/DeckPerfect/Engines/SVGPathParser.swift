import Foundation
import CoreGraphics

/// Translates the `d` attribute of a `<path>` into a `CGPath`.
///
/// It covers the whole grammar of SVG commands, arcs included: the subset
/// MathJax produces is much smaller, but the same routine also serves
/// hand-written `.svg` files, where nothing can be taken for granted.
public enum SVGPathParser {

    public static func path(from d: String) -> CGPath {
        let path = CGMutablePath()
        var scanner = Scanner(d)
        var current = CGPoint.zero
        var start = CGPoint.zero
        // The reflected control point for S/s and T/t.
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?
        var command: Character = " "

        func point(_ x: CGFloat, _ y: CGFloat, relative: Bool) -> CGPoint {
            relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
        }

        while true {
            scanner.skipSeparators()
            if let next = scanner.peekCommand() {
                command = next
                scanner.advance()
            } else if scanner.isAtEnd {
                break
            } else if command == " " {
                break   // numbers with no command to introduce them: malformed `d`
            }
            let lower = Character(command.lowercased())
            let relative = command.isLowercase

            switch lower {
            case "m":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                current = point(x, y, relative: relative)
                path.move(to: current)
                start = current
                // The pairs following an M count as L, by definition.
                command = relative ? "l" : "L"
                lastCubicControl = nil; lastQuadControl = nil

            case "l":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                current = point(x, y, relative: relative)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "h":
                guard let x = scanner.number() else { return path }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "v":
                guard let y = scanner.number() else { return path }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "c":
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c1 = point(x1, y1, relative: relative)
                let c2 = point(x2, y2, relative: relative)
                current = point(x, y, relative: relative)
                path.addCurve(to: current, control1: c1, control2: c2)
                lastCubicControl = c2; lastQuadControl = nil

            case "s":
                guard let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c1 = reflect(lastCubicControl, around: current)
                let c2 = point(x2, y2, relative: relative)
                current = point(x, y, relative: relative)
                path.addCurve(to: current, control1: c1, control2: c2)
                lastCubicControl = c2; lastQuadControl = nil

            case "q":
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c = point(x1, y1, relative: relative)
                current = point(x, y, relative: relative)
                path.addQuadCurve(to: current, control: c)
                lastQuadControl = c; lastCubicControl = nil

            case "t":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                let c = reflect(lastQuadControl, around: current)
                current = point(x, y, relative: relative)
                path.addQuadCurve(to: current, control: c)
                lastQuadControl = c; lastCubicControl = nil

            case "a":
                guard let rx = scanner.number(), let ry = scanner.number(),
                      let rotation = scanner.number(), let largeArc = scanner.flag(),
                      let sweep = scanner.flag(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let destination = point(x, y, relative: relative)
                addArc(to: path, from: current, to: destination, rx: rx, ry: ry,
                       rotation: rotation, largeArc: largeArc, sweep: sweep)
                current = destination
                lastCubicControl = nil; lastQuadControl = nil

            case "z":
                path.closeSubpath()
                current = start
                lastCubicControl = nil; lastQuadControl = nil

            default:
                return path
            }
            if scanner.isAtEnd { break }
        }
        return path
    }

    private static func reflect(_ control: CGPoint?, around point: CGPoint) -> CGPoint {
        guard let control else { return point }
        return CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y)
    }

    /// An elliptical arc per appendix F.6 of the SVG specification: it goes from
    /// the «endpoint» form to the «centre» one, then approximates it with a
    /// transformed unit arc.
    private static func addArc(to path: CGMutablePath, from: CGPoint, to: CGPoint,
                               rx: CGFloat, ry: CGFloat, rotation: CGFloat,
                               largeArc: Bool, sweep: Bool) {
        guard rx != 0, ry != 0 else { path.addLine(to: to); return }
        var rx = abs(rx), ry = abs(ry)
        let phi = rotation * .pi / 180
        let dx2 = (from.x - to.x) / 2, dy2 = (from.y - to.y) / 2
        let x1 = cos(phi) * dx2 + sin(phi) * dy2
        let y1 = -sin(phi) * dx2 + cos(phi) * dy2

        // Radii too small to join the two endpoints: they are scaled up.
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= sqrt(lambda)
            ry *= sqrt(lambda)
        }

        let sign: CGFloat = largeArc == sweep ? -1 : 1
        let numerator = max(rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1, 0)
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let coefficient = denominator == 0 ? 0 : sign * sqrt(numerator / denominator)
        let cx1 = coefficient * rx * y1 / ry
        let cy1 = -coefficient * ry * x1 / rx
        let cx = cos(phi) * cx1 - sin(phi) * cy1 + (from.x + to.x) / 2
        let cy = sin(phi) * cx1 + cos(phi) * cy1 + (from.y + to.y) / 2

        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let length = sqrt(ux * ux + uy * uy) * sqrt(vx * vx + vy * vy)
            guard length > 0 else { return 0 }
            let value = acos(min(max(dot / length, -1), 1))
            return ux * vy - uy * vx < 0 ? -value : value
        }
        let start = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var sweepAngle = angle((x1 - cx1) / rx, (y1 - cy1) / ry,
                               (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep && sweepAngle > 0 { sweepAngle -= 2 * .pi }
        if sweep && sweepAngle < 0 { sweepAngle += 2 * .pi }

        let transform = CGAffineTransform(translationX: cx, y: cy)
            .rotated(by: phi)
            .scaledBy(x: rx, y: ry)
        path.addArc(center: .zero, radius: 1, startAngle: start,
                    endAngle: start + sweepAngle, clockwise: sweepAngle < 0,
                    transform: transform)
    }
}

/// A minimal character scanner: `Foundation.Scanner` cannot tell apart the
/// joined flags of the arc commands (`a1 1 0 11 5 5`); this one can.
private struct Scanner {
    private let chars: [Character]
    private var index: Int

    init(_ string: String) {
        chars = Array(string)
        index = 0
    }

    var isAtEnd: Bool { index >= chars.count }

    mutating func advance() { index += 1 }

    mutating func skipSeparators() {
        while index < chars.count, chars[index] == "," || chars[index].isWhitespace {
            index += 1
        }
    }

    func peekCommand() -> Character? {
        guard index < chars.count else { return nil }
        let c = chars[index]
        return "MmLlHhVvCcSsQqTtAaZz".contains(c) ? c : nil
    }

    mutating func number() -> CGFloat? {
        skipSeparators()
        var text = ""
        if index < chars.count, chars[index] == "+" || chars[index] == "-" {
            text.append(chars[index]); index += 1
        }
        while index < chars.count, chars[index].isNumber || chars[index] == "." {
            text.append(chars[index]); index += 1
        }
        if index < chars.count, chars[index] == "e" || chars[index] == "E" {
            var exponent = String(chars[index]); index += 1
            if index < chars.count, chars[index] == "+" || chars[index] == "-" {
                exponent.append(chars[index]); index += 1
            }
            while index < chars.count, chars[index].isNumber {
                exponent.append(chars[index]); index += 1
            }
            text += exponent
        }
        guard let value = Double(text) else { return nil }
        return CGFloat(value)
    }

    /// In the arc commands the two flags are always a single digit, and may be
    /// joined to the number that follows.
    mutating func flag() -> Bool? {
        skipSeparators()
        guard index < chars.count, chars[index] == "0" || chars[index] == "1" else { return nil }
        defer { index += 1 }
        return chars[index] == "1"
    }
}
