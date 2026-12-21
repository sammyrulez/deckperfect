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
