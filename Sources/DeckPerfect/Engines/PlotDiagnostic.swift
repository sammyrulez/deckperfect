import Foundation
import CoreGraphics
import CoreText

/// The figure a chart shows when it cannot be drawn: a missing or malformed
/// dataset, a value that does not match its declared type, a mark that does
/// not exist.
///
/// It takes the place of the chart, at a chart's proportions, so that the slide
/// keeps its layout and the error is seen where it happens — on the projector
/// too, where `stderr` is not looked at. When the cause goes away (the file
/// comes back, the value is corrected) the chart takes its place again.
///
/// It is drawn with CoreGraphics into a one-page PDF, like the charts, so it
/// needs no engine.
public enum PlotDiagnostic {
    public static let heading = "Chart unavailable"

    public static func drawing(message: String, textColor: ColorValue,
                               background: ColorValue, fontName: String) -> VectorDrawing? {
        let size = CGSize(width: 640, height: 300)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        ctx.beginPDFPage(nil)

        let frame = box.insetBy(dx: 2, dy: 2)
        let path = CGPath(roundedRect: frame, cornerWidth: 14, cornerHeight: 14, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(background.blended(with: textColor, amount: 0.06).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(background.blended(with: textColor, amount: 0.45).cgColor)
        ctx.setLineWidth(2)
        ctx.setLineDash(phase: 0, lengths: [10, 6])
        ctx.strokePath()

        let bold = FontResolver.shared.font(named: fontName, size: 26, weight: .bold, italic: false)
        let regular = FontResolver.shared.font(named: fontName, size: 18, weight: .regular, italic: false)
        let text = NSMutableAttributedString()
        text.append(NSAttributedString(string: "⚠︎ " + heading + "\n", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): bold,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor.cgColor,
        ]))
        text.append(NSAttributedString(string: message, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): regular,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                background.blended(with: textColor, amount: 0.8).cgColor,
        ]))
        let setter = CTFramesetterCreateWithAttributedString(text)
        let textBox = frame.insetBy(dx: 30, dy: 28)
        let ctFrame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0),
                                               CGPath(rect: textBox, transform: nil), nil)
        CTFrameDraw(ctFrame, ctx)

        ctx.endPDFPage()
        ctx.closePDF()
        return VectorDrawing(pdf: data as Data, size: size)
    }
}
