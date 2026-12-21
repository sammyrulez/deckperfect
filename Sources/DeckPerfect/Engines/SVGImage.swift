import Foundation
import CoreGraphics

/// An SVG, parsed and ready to draw.
///
/// It covers the static subset of the format: groups, transforms, geometric
/// shapes, `<use>` and `<defs>`. That is enough for what MathJax produces —
/// which is the reason it exists — and for hand-drawn SVGs that use no text,
/// filters or animation.
public struct SVGImage {
    /// The root of the element tree.
    let root: SVGElement
    /// The elements indexed by `id`, to resolve the `<use>` references.
    let identified: [String: SVGElement]

    /// The internal coordinate system declared by `viewBox`.
    public let viewBox: CGRect
    /// The size declared by `width`/`height`, with its unit.
    public let declaredWidth: SVGLength?
    public let declaredHeight: SVGLength?
    /// `vertical-align` in the `style`: MathJax uses it to seat the formula on
    /// the baseline of the surrounding text.
    public let verticalAlign: SVGLength?

    /// The width/height ratio, to derive one dimension from the other.
    public var aspectRatio: CGFloat {
        guard viewBox.height > 0 else { return 1 }
        return viewBox.width / viewBox.height
    }

    public init?(data: Data) {
        guard let parsed = SVGElement.parse(data) else { return nil }
        root = parsed
        var index: [String: SVGElement] = [:]
        SVGImage.collectIdentifiers(parsed, into: &index)
        identified = index

        if let raw = parsed.attributes["viewbox"] {
            let numbers = raw.split(whereSeparator: { $0 == " " || $0 == "," })
                .compactMap { Double($0) }
            viewBox = numbers.count == 4
                ? CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
                : CGRect(x: 0, y: 0, width: 1, height: 1)
        } else {
            let width = SVGLength(parsed.attributes["width"])?.value ?? 1
            let height = SVGLength(parsed.attributes["height"])?.value ?? 1
            viewBox = CGRect(x: 0, y: 0, width: width, height: height)
        }
        declaredWidth = SVGLength(parsed.attributes["width"])
        declaredHeight = SVGLength(parsed.attributes["height"])
        verticalAlign = SVGImage.verticalAlign(inStyle: parsed.attributes["style"])
    }

    public init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url) else { return nil }
        self.init(data: data)
    }

    private static func collectIdentifiers(_ element: SVGElement,
                                           into index: inout [String: SVGElement]) {
        if let id = element.attributes["id"] { index[id] = element }
        for child in element.children { collectIdentifiers(child, into: &index) }
    }

    private static func verticalAlign(inStyle style: String?) -> SVGLength? {
        guard let style else { return nil }
        for declaration in style.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2,
                  parts[0].trimmingCharacters(in: .whitespaces) == "vertical-align"
            else { continue }
            return SVGLength(String(parts[1]).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    // MARK: - Drawing

    /// Draws the image inside `rect`, in a context whose origin is at the bottom.
    ///
    /// `color` replaces `currentColor` and acts as the default fill: this is how
    /// a formula takes the colour of the text around it.
    public func draw(in ctx: CGContext, rect: CGRect, color: CGColor) {
        guard viewBox.width > 0, viewBox.height > 0 else { return }
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width / viewBox.width, y: rect.height / viewBox.height)
        // SVG has its y axis pointing down: it is flipped once, right here.
        ctx.translateBy(x: -viewBox.minX, y: viewBox.maxY)
        ctx.scaleBy(x: 1, y: -1)
        let state = SVGPaintState(fill: color, stroke: nil, strokeWidth: 1,
                                  opacity: 1, evenOdd: false, currentColor: color)
        render(root, in: ctx, state: state, depth: 0)
        ctx.restoreGState()
    }

    private func render(_ element: SVGElement, in ctx: CGContext,
                        state inherited: SVGPaintState, depth: Int) {
        // A `<use>` pointing at an ancestor would recurse forever.
        guard depth < 24 else { return }
        let state = inherited.applying(element.attributes)

        switch element.name {
        case "defs", "symbol", "clippath", "mask", "metadata", "title", "desc", "style":
            return
        default:
            break
        }

        ctx.saveGState()
        if let transform = SVGTransform.parse(element.attributes["transform"]) {
            ctx.concatenate(transform)
        }

        switch element.name {
        case "use":
            let x = SVGLength(element.attributes["x"])?.value ?? 0
            let y = SVGLength(element.attributes["y"])?.value ?? 0
            if x != 0 || y != 0 { ctx.translateBy(x: x, y: y) }
            let reference = element.attributes["xlink:href"] ?? element.attributes["href"] ?? ""
            if reference.hasPrefix("#"), let target = identified[String(reference.dropFirst())] {
                render(target, in: ctx, state: state, depth: depth + 1)
            }

        case "svg", "g", "a":
            for child in element.children {
                render(child, in: ctx, state: state, depth: depth + 1)
            }

        default:
            if let path = SVGImage.geometry(of: element) {
                paint(path, in: ctx, state: state)
            }
        }

        ctx.restoreGState()
    }

    private func paint(_ path: CGPath, in ctx: CGContext, state: SVGPaintState) {
        if let fill = state.fill {
            ctx.addPath(path)
            ctx.setFillColor(state.opacity < 1 ? fill.copy(alpha: state.opacity) ?? fill : fill)
            ctx.fillPath(using: state.evenOdd ? .evenOdd : .winding)
        }
        if let stroke = state.stroke, state.strokeWidth > 0 {
            ctx.addPath(path)
            ctx.setStrokeColor(state.opacity < 1 ? stroke.copy(alpha: state.opacity) ?? stroke : stroke)
            ctx.setLineWidth(state.strokeWidth)
            ctx.strokePath()
        }
    }

    /// The outline of a shape, whatever shape it is.
    static func geometry(of element: SVGElement) -> CGPath? {
        func length(_ key: String) -> CGFloat { SVGLength(element.attributes[key])?.value ?? 0 }

        switch element.name {
        case "path":
            guard let d = element.attributes["d"], !d.isEmpty else { return nil }
            return SVGPathParser.path(from: d)

        case "rect":
            let rect = CGRect(x: length("x"), y: length("y"),
                              width: length("width"), height: length("height"))
            guard rect.width > 0, rect.height > 0 else { return nil }
            let rx = length("rx"), ry = length("ry")
            if rx > 0 || ry > 0 {
                return CGPath(roundedRect: rect, cornerWidth: rx > 0 ? rx : ry,
                              cornerHeight: ry > 0 ? ry : rx, transform: nil)
            }
            return CGPath(rect: rect, transform: nil)

        case "circle":
            let r = length("r")
            guard r > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: length("cx") - r, y: length("cy") - r,
                                            width: r * 2, height: r * 2), transform: nil)

        case "ellipse":
            let rx = length("rx"), ry = length("ry")
            guard rx > 0, ry > 0 else { return nil }
            return CGPath(ellipseIn: CGRect(x: length("cx") - rx, y: length("cy") - ry,
                                            width: rx * 2, height: ry * 2), transform: nil)

        case "line":
            let path = CGMutablePath()
            path.move(to: CGPoint(x: length("x1"), y: length("y1")))
            path.addLine(to: CGPoint(x: length("x2"), y: length("y2")))
            return path

        case "polygon", "polyline":
            guard let raw = element.attributes["points"] else { return nil }
            let numbers = raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" })
                .compactMap { Double($0) }
            guard numbers.count >= 4 else { return nil }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: numbers[0], y: numbers[1]))
            var i = 2
            while i + 1 < numbers.count {
                path.addLine(to: CGPoint(x: numbers[i], y: numbers[i + 1]))
                i += 2
            }
            if element.name == "polygon" { path.closeSubpath() }
            return path

        default:
            return nil
        }
    }
}

// MARK: - Inherited drawing state

struct SVGPaintState {
    var fill: CGColor?
    var stroke: CGColor?
    var strokeWidth: CGFloat
    var opacity: CGFloat
    var evenOdd: Bool
    var currentColor: CGColor

    /// Applies the presentation attributes of an element on top of the inherited
    /// state. MathJax SVGs carry them as attributes, not as CSS.
    func applying(_ attributes: [String: String]) -> SVGPaintState {
        var out = self
        var declarations = attributes
        // The inline `style` beats the attributes, as it does in a browser.
        if let style = attributes["style"] {
            for declaration in style.split(separator: ";") {
                let parts = declaration.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { continue }
                declarations[parts[0].trimmingCharacters(in: .whitespaces).lowercased()] =
                    parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        if let raw = declarations["fill"] {
            out.fill = SVGColor.parse(raw, currentColor: currentColor)
        }
        if let raw = declarations["stroke"] {
            out.stroke = SVGColor.parse(raw, currentColor: currentColor)
        }
        if let raw = declarations["stroke-width"], let value = SVGLength(raw)?.value {
            out.strokeWidth = value
        }
        if let raw = declarations["opacity"], let value = Double(raw) {
            out.opacity = self.opacity * CGFloat(value)
        }
        if let raw = declarations["fill-rule"] {
            out.evenOdd = raw.trimmingCharacters(in: .whitespaces) == "evenodd"
        }
        if let raw = declarations["color"],
           let color = SVGColor.parse(raw, currentColor: currentColor) {
            out.currentColor = color
        }
        return out
    }
}
