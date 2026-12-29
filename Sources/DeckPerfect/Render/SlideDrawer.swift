import Foundation
import CoreGraphics

/// Draws an already laid-out slide into any context: PDF or bitmap.
/// It knows nothing about the PDF (pages, destinations, annotations): it is the
/// single drawing path, shared by PDF and screen.
public struct SlideDrawer {
    private let images: ImageLoader
    private let debugFrames: Bool

    public init(images: ImageLoader, debugFrames: Bool) {
        self.images = images
        self.debugFrames = debugFrames
    }

    public func draw(_ result: SlideLayoutResult, in ctx: CGContext, canvasSize: CGSize) {
        ctx.setFillColor(result.backgroundColor.cgColor)
        ctx.fill(CGRect(origin: .zero, size: canvasSize))
        if let gradient = result.backgroundGradient {
            SlideDrawer.fill(gradient, in: ctx, size: canvasSize)
        }

        for placed in result.backgroundImages {
            drawBackground(placed, in: ctx, canvasHeight: canvasSize.height)
        }

        for item in result.content {
            item.node.draw(in: ctx, topLeft: item.origin, canvasHeight: canvasSize.height)
            if debugFrames { stroke(item, in: ctx, canvasHeight: canvasSize.height) }
        }
        for item in result.chrome {
            item.node.draw(in: ctx, topLeft: item.origin, canvasHeight: canvasSize.height)
        }
    }

    /// A linear gradient over the whole canvas. The angle is clockwise from
    /// left → right in slide coordinates (y down); CoreGraphics has y up.
    public static func fill(_ gradient: BackgroundGradient, in ctx: CGContext, size: CGSize) {
        let colors = gradient.colors.map(\.cgColor) as CFArray
        guard let cgGradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                                          locations: gradient.locations) else { return }
        let radians = gradient.angle * .pi / 180
        let direction = CGVector(dx: cos(radians), dy: -sin(radians))
        let length = abs(size.width * cos(radians)) + abs(size.height * sin(radians))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let start = CGPoint(x: center.x - direction.dx * length / 2, y: center.y - direction.dy * length / 2)
        let end = CGPoint(x: center.x + direction.dx * length / 2, y: center.y + direction.dy * length / 2)
        ctx.saveGState()
        ctx.clip(to: CGRect(origin: .zero, size: size))
        ctx.drawLinearGradient(cgGradient, start: start, end: end,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private func drawBackground(_ placed: PlacedImage, in ctx: CGContext,
                                canvasHeight: CGFloat) {
        let rect = CGRect(x: placed.rect.minX,
                          y: canvasHeight - placed.rect.maxY,
                          width: placed.rect.width,
                          height: placed.rect.height)
        ctx.saveGState()
        ctx.clip(to: rect)
        guard var image = placed.image else {
            ctx.setFillColor(placed.placeholder.cgColor)
            ctx.fill(rect)
            ctx.restoreGState()
            return
        }
        image = images.process(image, filter: placed.filter,
                               modifiers: placed.modifiers, targetHeight: rect.height)
        if let opacity = placed.opacity { ctx.setAlpha(CGFloat(max(0, min(1, opacity)))) }
        // Proportional fill (aspect fill), the way a slide background works.
        let imageAspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
        let rectAspect = rect.width / max(rect.height, 1)
        var drawRect = rect
        if imageAspect > rectAspect {
            drawRect.size.width = rect.height * imageAspect
            drawRect.origin.x = rect.midX - drawRect.width / 2
        } else {
            drawRect.size.height = rect.width / imageAspect
            drawRect.origin.y = rect.midY - drawRect.height / 2
        }
        ctx.draw(image, in: drawRect)
        ctx.restoreGState()
    }

    private func stroke(_ item: PlacedNode, in ctx: CGContext, canvasHeight: CGFloat) {
        let rect = CGRect(x: item.origin.x,
                          y: canvasHeight - item.origin.y - item.node.size.height,
                          width: item.node.size.width, height: item.node.size.height)
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0, blue: 0.4, alpha: 0.5))
        ctx.setLineWidth(0.5)
        ctx.stroke(rect)
        ctx.restoreGState()
    }
}
