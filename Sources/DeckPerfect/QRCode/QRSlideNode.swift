import Foundation
import CoreGraphics

/// The two colours a QR code is drawn with: `dark` for the modules, `light` for
/// the tile and the quiet zone around them.
///
/// The rule is the one Deckset documents: the theme's foreground and
/// background are used when both are fully opaque and their contrast ratio is
/// at least 4.5:1; on a dark theme they are swapped, because readers expect
/// dark modules on a light ground; anything else falls back to black on white.
public struct QRColors: Equatable {
    public var dark: ColorValue
    public var light: ColorValue

    public init(dark: ColorValue, light: ColorValue) {
        self.dark = dark
        self.light = light
    }

    /// The minimum WCAG contrast ratio between the two colours.
    public static let minimumContrast = 4.5

    public static func resolve(foreground: ColorValue, background: ColorValue) -> QRColors {
        guard foreground.alpha >= 1, background.alpha >= 1,
              contrastRatio(foreground, background) >= minimumContrast
        else { return QRColors(dark: .black, light: .white) }
        return foreground.relativeLuminance <= background.relativeLuminance
            ? QRColors(dark: foreground, light: background)
            : QRColors(dark: background, light: foreground)
    }

    /// The WCAG 2.1 contrast ratio, from 1 (identical) to 21 (black on white).
    public static func contrastRatio(_ a: ColorValue, _ b: ColorValue) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

/// A QR code on the slide: a square tile in the light colour, with the quiet
/// zone of four modules on every side and the modules in the dark colour — or,
/// when the text could not be encoded, the same tile with the reason written
/// on it, the "readable error image" Deckset shows.
///
/// **Sharp at any size.** The modules are vector rectangles: each row's runs of
/// dark modules become one rectangle, and the whole code is a single path
/// filled once, so no viewer shows hairline seams between neighbours. In a
/// bitmap context — the projector rasteriser, which scales the slide by a
/// fractional factor — every module edge is snapped to a device pixel, so the
/// modules come out with hard edges instead of grey anti-aliased borders. A PDF
/// context has no pixels: there the geometry stays exact.
public final class QRSlideNode: SlideNode {
    public enum Content: Equatable {
        case code(QRCode)
        /// The reason the code could not be generated.
        case failure(String)
    }

    /// Modules of quiet zone on each side, as the standard requires.
    public static let quietZone = 4

    public let kind: NodeKind = .image
    public let referenceFontSize: CGFloat
    public let content: Content
    /// The side of the tile, quiet zone included.
    public let side: CGFloat
    public let colors: QRColors
    private let message: TextBlock?
    private let alignment: TextAlign
    private let availableWidth: CGFloat

    public init(content: Content, side: CGFloat, colors: QRColors, message: TextBlock?,
                alignment: TextAlign, availableWidth: CGFloat, referenceFontSize: CGFloat) {
        self.content = content
        self.side = side
        self.colors = colors
        self.message = message
        self.alignment = alignment
        self.availableWidth = max(availableWidth, side)
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { CGSize(width: availableWidth, height: side) }
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { side }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        var left = topLeft.x
        switch alignment {
        case .center: left += (availableWidth - side) / 2
        case .right: left += availableWidth - side
        default: break
        }
        let top = canvasHeight - topLeft.y  // y grows upwards in CoreGraphics

        switch content {
        case .code(let code):
            drawCode(code, in: ctx, left: left, top: top)
        case .failure:
            drawFailure(in: ctx, left: left, top: top,
                        topLeft: CGPoint(x: left, y: topLeft.y), canvasHeight: canvasHeight)
        }
    }

    /// The module boundaries along one axis, `count + 1` of them, snapped to the
    /// device pixels when the context has pixels.
    private func boundaries(from start: CGFloat, step: CGFloat, count: Int,
                            horizontal: Bool, in ctx: CGContext) -> [CGFloat] {
        // Only a bitmap context has a width: PDF contexts report 0.
        let snaps = ctx.width > 0
        return (0...count).map { i in
            let value = start + step * CGFloat(i)
            guard snaps else { return value }
            let point = horizontal ? CGPoint(x: value, y: 0) : CGPoint(x: 0, y: value)
            var device = ctx.convertToDeviceSpace(point)
            device.x.round()
            device.y.round()
            let back = ctx.convertToUserSpace(device)
            return horizontal ? back.x : back.y
        }
    }

    private func drawCode(_ code: QRCode, in ctx: CGContext, left: CGFloat, top: CGFloat) {
        let count = code.size + 2 * QRSlideNode.quietZone
        let module = side / CGFloat(count)
        let xs = boundaries(from: left, step: module, count: count, horizontal: true, in: ctx)
        // Downwards from the top edge: ys[r] is the top of row r.
        let ys = boundaries(from: top, step: -module, count: count, horizontal: false, in: ctx)

        ctx.saveGState()
        ctx.setFillColor(colors.light.cgColor)
        ctx.fill(CGRect(x: xs[0], y: ys[count], width: xs[count] - xs[0], height: ys[0] - ys[count]))

        let path = CGMutablePath()
        let offset = QRSlideNode.quietZone
        for y in 0..<code.size {
            var x = 0
            while x < code.size {
                guard code[x, y] else { x += 1; continue }
                let start = x
                while x < code.size, code[x, y] { x += 1 }
                path.addRect(CGRect(x: xs[start + offset], y: ys[y + offset + 1],
                                    width: xs[x + offset] - xs[start + offset],
                                    height: ys[y + offset] - ys[y + offset + 1]))
            }
        }
        ctx.addPath(path)
        ctx.setFillColor(colors.dark.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// The error tile: the light square with a thin outline in the dark colour,
    /// and the reason in the middle.
    private func drawFailure(in ctx: CGContext, left: CGFloat, top: CGFloat,
                             topLeft: CGPoint, canvasHeight: CGFloat) {
        let rect = CGRect(x: left, y: top - side, width: side, height: side)
        let line = max(side / 120, 0.75)
        ctx.saveGState()
        ctx.setFillColor(colors.light.cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(colors.dark.cgColor)
        ctx.stroke(rect.insetBy(dx: line / 2, dy: line / 2), width: line)
        ctx.restoreGState()

        if let message {
            let origin = CGPoint(x: topLeft.x + (side - message.size.width) / 2,
                                 y: topLeft.y + max((side - message.size.height) / 2, 0))
            message.draw(in: ctx, topLeft: origin, canvasHeight: canvasHeight)
        }
    }
}
