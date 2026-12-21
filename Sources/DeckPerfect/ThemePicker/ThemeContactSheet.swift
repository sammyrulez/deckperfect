import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// One preview on the sheet, with the label that says how to ask for it.
public struct ContactCell {
    public var image: CGImage?
    public var label: String
    /// The deck's current theme: outlined.
    public var highlighted: Bool

    public init(image: CGImage?, label: String, highlighted: Bool = false) {
        self.image = image
        self.label = label
        self.highlighted = highlighted
    }
}

/// Composes theme previews into a single labelled image, one row after the
/// other: what the MCP server hands the client to show the user.
public enum ThemeContactSheet {
    /// The largest side the sheet may have: past it the caller pages.
    public static let maxSide = 4096

    private static let margin: CGFloat = 24
    private static let gap: CGFloat = 16
    private static let labelHeight: CGFloat = 26
    private static let fontSize: CGFloat = 15

    /// One row: the cell, its label and the gap before the next row.
    public static func rowHeight(cellSize: CGSize) -> CGFloat {
        cellSize.height + labelHeight + gap
    }

    /// How many rows fit in `maxSide`.
    public static func rowsPerPage(cellSize: CGSize) -> Int {
        max(Int((CGFloat(maxSide) - 2 * margin + gap) / rowHeight(cellSize: cellSize)), 1)
    }

    public static func image(rows: [[ContactCell]], cellSize: CGSize) -> CGImage? {
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return nil }
        let width = Int((2 * margin + CGFloat(columns) * cellSize.width + CGFloat(columns - 1) * gap).rounded(.up))
        let height = Int((2 * margin + CGFloat(rows.count) * rowHeight(cellSize: cellSize) - gap).rounded(.up))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.95, blue: 0.94, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        for (row, cells) in rows.enumerated() {
            // CoreGraphics counts from the bottom: the first row is at the top.
            let top = CGFloat(height) - margin - CGFloat(row) * rowHeight(cellSize: cellSize)
            for (column, cell) in cells.enumerated() {
                let frame = CGRect(x: margin + CGFloat(column) * (cellSize.width + gap),
                                   y: top - cellSize.height, width: cellSize.width, height: cellSize.height)
                if let image = cell.image {
                    ctx.draw(image, in: frame)
                } else {
                    ctx.setFillColor(CGColor(srgbRed: 0.82, green: 0.82, blue: 0.82, alpha: 1))
                    ctx.fill(frame)
                }
                if cell.highlighted {
                    ctx.setStrokeColor(CGColor(srgbRed: 0.10, green: 0.45, blue: 0.95, alpha: 1))
                    ctx.setLineWidth(4)
                    ctx.stroke(frame.insetBy(dx: -3, dy: -3))
                } else {
                    ctx.setStrokeColor(CGColor(srgbRed: 0.75, green: 0.75, blue: 0.75, alpha: 1))
                    ctx.setLineWidth(1)
                    ctx.stroke(frame.insetBy(dx: -0.5, dy: -0.5))
                }
                drawLabel(cell.label, bold: cell.highlighted, font: font, in: ctx,
                          at: CGPoint(x: frame.minX, y: frame.minY - labelHeight + 7))
            }
        }
        return ctx.makeImage()
    }

    private static func drawLabel(_ text: String, bold: Bool, font: CTFont, in ctx: CGContext, at point: CGPoint) {
        let face = bold ? (CTFontCreateCopyWithSymbolicTraits(font, fontSize, nil, .traitBold, .traitBold) ?? font)
                        : font
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): face,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }

    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
