import Foundation
import CoreGraphics

/// A node of the SVG tree. Element names and attribute keys are lowercased:
/// SVG is case-sensitive only for the values.
final class SVGElement {
    let name: String
    var attributes: [String: String]
    var children: [SVGElement] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    /// Parses an SVG document. Returns `nil` when it is not valid XML or when it
    /// has no `<svg>` root element.
    static func parse(_ data: Data) -> SVGElement? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        guard parser.parse(), let root = builder.root, root.name == "svg" else { return nil }
        return root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: SVGElement?
        private var stack: [SVGElement] = []

        func parser(_ parser: XMLParser, didStartElement name: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            var normalized: [String: String] = [:]
            normalized.reserveCapacity(attributes.count)
            for (key, value) in attributes { normalized[key.lowercased()] = value }
            let element = SVGElement(name: name.lowercased(), attributes: normalized)
            if let parent = stack.last {
                parent.children.append(element)
            } else {
                root = element
            }
            stack.append(element)
        }

        func parser(_ parser: XMLParser, didEndElement name: String,
                    namespaceURI: String?, qualifiedName: String?) {
            if !stack.isEmpty { stack.removeLast() }
        }
    }
}

/// An SVG length with its unit. `ex` and `em` stay symbolic until the font that
/// must interpret them is known.
public struct SVGLength {
    public enum Unit: String {
        case none = "", px, pt, ex, em, percent = "%", mm, cm, inch = "in", pc
    }

    public var value: CGFloat
    public var unit: Unit

    public init?(_ raw: String?) {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return nil }
        // An exponent is accepted only when it really is one: in `24.888ex` that
        // `e` opens the unit, not a power of ten.
        let chars = Array(text)
        var index = 0
        if index < chars.count, chars[index] == "+" || chars[index] == "-" { index += 1 }
        while index < chars.count, chars[index].isNumber || chars[index] == "." { index += 1 }
        if index < chars.count, chars[index] == "e" {
            var lookahead = index + 1
            if lookahead < chars.count, chars[lookahead] == "+" || chars[lookahead] == "-" {
                lookahead += 1
            }
            if lookahead < chars.count, chars[lookahead].isNumber {
                index = lookahead
                while index < chars.count, chars[index].isNumber { index += 1 }
            }
        }
        guard let number = Double(String(chars[0..<index])) else { return nil }
        value = CGFloat(number)
        unit = Unit(rawValue: String(chars[index...])) ?? .none
    }

    /// The measure in points, given the reference font size.
    /// `ex` is the x-height and `em` the body size: this is how MathJax states
    /// its formulas, so that they follow the surrounding text.
    public func points(fontSize: CGFloat, xHeight: CGFloat) -> CGFloat {
        switch unit {
        case .ex: return value * xHeight
        case .em: return value * fontSize
        case .pt, .none, .px: return value
        case .mm: return value * 72 / 25.4
        case .cm: return value * 72 / 2.54
        case .inch: return value * 72
        case .pc: return value * 12
        case .percent: return value / 100
        }
    }
}

enum SVGColor {
    /// The names that actually show up in generated SVGs; for everything else
    /// the hexadecimal notation applies.
    private static let named: [String: (Double, Double, Double)] = [
        "black": (0, 0, 0), "white": (1, 1, 1), "red": (1, 0, 0),
        "green": (0, 0.5, 0), "blue": (0, 0, 1), "yellow": (1, 1, 0),
        "gray": (0.5, 0.5, 0.5), "grey": (0.5, 0.5, 0.5), "orange": (1, 0.65, 0),
        "purple": (0.5, 0, 0.5), "silver": (0.75, 0.75, 0.75), "navy": (0, 0, 0.5),
        "teal": (0, 0.5, 0.5), "olive": (0.5, 0.5, 0), "maroon": (0.5, 0, 0),
        "lime": (0, 1, 0), "aqua": (0, 1, 1), "cyan": (0, 1, 1),
        "fuchsia": (1, 0, 1), "magenta": (1, 0, 1),
    ]

    static func parse(_ raw: String, currentColor: CGColor) -> CGColor? {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if text == "none" || text == "transparent" { return nil }
        if text == "currentcolor" { return currentColor }
        if let named = named[text] {
            return CGColor(srgbRed: named.0, green: named.1, blue: named.2, alpha: 1)
        }
        if text.hasPrefix("#") { return hex(String(text.dropFirst())) }
        if text.hasPrefix("rgb") {
            let inner = text.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }
            let parts = inner.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count >= 3 else { return nil }
            func channel(_ s: String) -> Double {
                s.hasSuffix("%") ? (Double(s.dropLast()) ?? 0) / 100 : (Double(s) ?? 0) / 255
            }
            let alpha = parts.count > 3 ? Double(parts[3]) ?? 1 : 1
            return CGColor(srgbRed: channel(parts[0]), green: channel(parts[1]),
                           blue: channel(parts[2]), alpha: alpha)
        }
        return nil
    }

    private static func hex(_ digits: String) -> CGColor? {
        let chars = Array(digits)
        func value(_ slice: [Character]) -> Double? {
            guard let v = UInt8(String(slice), radix: 16) else { return nil }
            return Double(v) / 255
        }
        switch chars.count {
        case 3, 4:
            guard let r = value([chars[0], chars[0]]), let g = value([chars[1], chars[1]]),
                  let b = value([chars[2], chars[2]]) else { return nil }
            let a = chars.count == 4 ? value([chars[3], chars[3]]) ?? 1 : 1
            return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        case 6, 8:
            guard let r = value(Array(chars[0..<2])), let g = value(Array(chars[2..<4])),
                  let b = value(Array(chars[4..<6])) else { return nil }
            let a = chars.count == 8 ? value(Array(chars[6..<8])) ?? 1 : 1
            return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        default:
            return nil
        }
    }
}

enum SVGTransform {
    /// Parses a `translate(…) scale(…) matrix(…)` list, applied left to right as
    /// the specification requires.
    static func parse(_ raw: String?) -> CGAffineTransform? {
        guard let raw, !raw.isEmpty else { return nil }
        var result = CGAffineTransform.identity
        var found = false
        var rest = Substring(raw)

        while let open = rest.firstIndex(of: "("), let close = rest.firstIndex(of: ")") {
            let name = rest[rest.startIndex..<open]
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")).lowercased()
            let numbers = rest[rest.index(after: open)..<close]
                .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" })
                .compactMap { Double($0) }
                .map { CGFloat($0) }
            rest = rest[rest.index(after: close)...]

            let step: CGAffineTransform
            switch name {
            case "translate" where !numbers.isEmpty:
                step = CGAffineTransform(translationX: numbers[0],
                                         y: numbers.count > 1 ? numbers[1] : 0)
            case "scale" where !numbers.isEmpty:
                step = CGAffineTransform(scaleX: numbers[0],
                                         y: numbers.count > 1 ? numbers[1] : numbers[0])
            case "rotate" where !numbers.isEmpty:
                let radians = numbers[0] * .pi / 180
                if numbers.count >= 3 {
                    step = CGAffineTransform(translationX: numbers[1], y: numbers[2])
                        .rotated(by: radians)
                        .translatedBy(x: -numbers[1], y: -numbers[2])
                } else {
                    step = CGAffineTransform(rotationAngle: radians)
                }
            case "matrix" where numbers.count >= 6:
                step = CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2],
                                         d: numbers[3], tx: numbers[4], ty: numbers[5])
            case "skewx" where !numbers.isEmpty:
                step = CGAffineTransform(a: 1, b: 0, c: tan(numbers[0] * .pi / 180),
                                         d: 1, tx: 0, ty: 0)
            case "skewy" where !numbers.isEmpty:
                step = CGAffineTransform(a: 1, b: tan(numbers[0] * .pi / 180), c: 0,
                                         d: 1, tx: 0, ty: 0)
            default:
                continue
            }
            result = step.concatenating(result)
            found = true
        }
        return found ? result : nil
    }
}
