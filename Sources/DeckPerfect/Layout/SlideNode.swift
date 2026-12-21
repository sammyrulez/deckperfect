import Foundation
import CoreGraphics
import CoreText

/// The node classes the spacing rules work with.
public enum NodeKind: Hashable {
    case header(Int)
    case paragraph
    case list
    case code
    case quote
    case quoteAuthor
    case table
    case rule
    case image
    case footnote
}

/// A laid-out node of the slide. It exposes the metrics the optical spacing
/// needs (baseline → cap-height).
public protocol SlideNode: AnyObject {
    var kind: NodeKind { get }
    var size: CGSize { get }
    /// The reference font size of the node, for the spacing constants.
    var referenceFontSize: CGFloat { get }
    var topToCapHeight: CGFloat { get }
    var topToLastBaseline: CGFloat { get }
    var bottomUnusedSpace: CGFloat { get }
    func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat)
    /// The links drawn during the last `draw`, for the PDF annotation.
    var drawnLinks: [TextBlock.LinkBox] { get }
}

public extension SlideNode {
    /// The "optical" bottom edge: it excludes the white below the last baseline.
    var opticalHeight: CGFloat { size.height - bottomUnusedSpace }

    /// A node without text has no links.
    var drawnLinks: [TextBlock.LinkBox] { [] }
}

// MARK: - Text node

public final class TextSlideNode: SlideNode {
    public let kind: NodeKind
    public let referenceFontSize: CGFloat
    private let block: TextBlock

    public init(kind: NodeKind, block: TextBlock, referenceFontSize: CGFloat) {
        self.kind = kind
        self.block = block
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { block.size }
    public var topToCapHeight: CGFloat { block.topToCapHeight }
    public var topToLastBaseline: CGFloat { block.topToLastBaseline }
    public var bottomUnusedSpace: CGFloat { block.bottomUnusedSpace }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        block.draw(in: ctx, topLeft: topLeft, canvasHeight: canvasHeight)
    }

    public var drawnLinks: [TextBlock.LinkBox] { block.drawnLinks }
}

// MARK: - Code block with a background

public final class CodeSlideNode: SlideNode {
    /// The three dots of the macOS window, from the left.
    public static let macOSControls: [ColorValue] = [
        ColorValue(red: 1, green: 0.37, blue: 0.35),
        ColorValue(red: 1, green: 0.74, blue: 0.19),
        ColorValue(red: 0.16, green: 0.79, blue: 0.25),
    ]

    public let kind: NodeKind = .code
    public let referenceFontSize: CGFloat
    private let block: TextBlock
    private let padding: CGFloat
    private let background: ColorValue?
    private let cornerRadius: CGFloat
    private let titleBarHeight: CGFloat
    private let title: NSAttributedString?
    private let controlColors: [ColorValue]?

    public init(block: TextBlock, referenceFontSize: CGFloat,
                padding: CGFloat, background: ColorValue?, cornerRadius: CGFloat,
                titleBarHeight: CGFloat = 0, title: NSAttributedString? = nil,
                controlColors: [ColorValue]? = nil) {
        self.block = block
        self.referenceFontSize = referenceFontSize
        self.padding = padding
        self.background = background
        self.cornerRadius = cornerRadius
        self.titleBarHeight = titleBarHeight
        self.title = title
        self.controlColors = controlColors
    }

    public var size: CGSize {
        CGSize(width: block.size.width + padding * 2,
               height: block.size.height + padding * 2 + titleBarHeight)
    }
    // For a block with a background the optical edge is the panel, not the
    // cap-height: the spacing is measured against the edge of the box.
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { size.height }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        let rect = CGRect(x: topLeft.x, y: canvasHeight - topLeft.y - size.height,
                          width: size.width, height: size.height)
        if let background {
            ctx.saveGState()
            ctx.setFillColor(background.cgColor)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cornerRadius,
                               cornerHeight: cornerRadius, transform: nil))
            ctx.fillPath()
            ctx.restoreGState()
        }
        if titleBarHeight > 0 { drawTitleBar(in: ctx, rect: rect, canvasHeight: canvasHeight) }
        block.draw(in: ctx,
                   topLeft: CGPoint(x: topLeft.x + padding,
                                    y: topLeft.y + padding + titleBarHeight),
                   canvasHeight: canvasHeight)
    }

    /// The macOS window bar: three dots on the left, and a title centred and
    /// truncated before it reaches them.
    private func drawTitleBar(in ctx: CGContext, rect: CGRect, canvasHeight: CGFloat) {
        let radius = titleBarHeight * 0.16
        let spacing = radius * 3.2
        let centerY = rect.maxY - titleBarHeight / 2
        var x = rect.minX + padding + radius

        if let controlColors {
            ctx.saveGState()
            for color in controlColors {
                ctx.setFillColor(color.cgColor)
                ctx.fillEllipse(in: CGRect(x: x - radius, y: centerY - radius,
                                           width: radius * 2, height: radius * 2))
                x += spacing
            }
            ctx.restoreGState()
        }

        guard let title else { return }
        // The title must not reach the dots: it is centred in the space that
        // stays symmetric with respect to them.
        let controlsWidth = x - rect.minX
        let available = max(rect.width - controlsWidth * 2, 1)
        let line = TextBlock(attributed: title, width: available)
        let originX = rect.minX + controlsWidth + max(available - line.size.width, 0) / 2
        let originY = canvasHeight - (centerY + line.size.height / 2)
        line.draw(in: ctx, topLeft: CGPoint(x: originX, y: originY), canvasHeight: canvasHeight)
    }

    public var drawnLinks: [TextBlock.LinkBox] { block.drawnLinks }
}

// MARK: - Horizontal rule

public final class RuleSlideNode: SlideNode {
    public let kind: NodeKind = .rule
    public let referenceFontSize: CGFloat
    private let width: CGFloat
    private let thickness: CGFloat
    private let color: ColorValue

    public init(width: CGFloat, thickness: CGFloat, color: ColorValue, referenceFontSize: CGFloat) {
        self.width = width
        self.thickness = thickness
        self.color = color
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { CGSize(width: width, height: thickness) }
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { thickness }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        let rect = CGRect(x: topLeft.x, y: canvasHeight - topLeft.y - thickness,
                          width: width, height: thickness)
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        ctx.restoreGState()
    }
}

// MARK: - Table

public final class TableSlideNode: SlideNode {
    public struct Cell {
        public var block: TextBlock
        public var alignment: TextAlign
    }

    private struct Row {
        var cells: [Cell]
        /// The largest distance from the top edge to the first baseline: every
        /// cell of the row aligns on this value.
        var baseline: CGFloat
        var height: CGFloat
    }

    public let kind: NodeKind = .table
    public let referenceFontSize: CGFloat

    private let rows: [Row]
    private let hasHeader: Bool
    private let columnWidths: [CGFloat]
    private let margin: CGFloat
    private let separatorHeight: CGFloat
    private let separatorColor: ColorValue
    private let totalSize: CGSize

    public init(headerCells: [Cell], bodyRows: [[Cell]], columnWidths: [CGFloat],
                margin: CGFloat, separatorHeight: CGFloat, separatorColor: ColorValue,
                referenceFontSize: CGFloat) {
        self.columnWidths = columnWidths
        self.margin = margin
        self.separatorHeight = separatorHeight
        self.separatorColor = separatorColor
        self.referenceFontSize = referenceFontSize
        self.hasHeader = !headerCells.isEmpty

        func makeRow(_ cells: [Cell]) -> Row {
            let baseline = cells.map(\.block.topToFirstBaseline).max() ?? 0
            let below = cells.map { $0.block.size.height - $0.block.topToFirstBaseline }.max() ?? 0
            return Row(cells: cells, baseline: baseline, height: baseline + below)
        }

        var all: [Row] = []
        if !headerCells.isEmpty { all.append(makeRow(headerCells)) }
        all.append(contentsOf: bodyRows.map(makeRow))
        self.rows = all

        let count = CGFloat(all.count)
        let height = all.map(\.height).reduce(0, +) + margin * count
            + separatorHeight * max(count - 1, 0)
        self.totalSize = CGSize(width: columnWidths.reduce(0, +), height: height)
    }

    public var size: CGSize { totalSize }
    public var topToCapHeight: CGFloat { margin / 2 }
    public var topToLastBaseline: CGFloat { totalSize.height - margin / 2 }
    public var bottomUnusedSpace: CGFloat { margin / 2 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        var y = topLeft.y
        for (rowIndex, row) in rows.enumerated() {
            y += margin / 2
            var x = topLeft.x
            for (columnIndex, cell) in row.cells.enumerated() where columnIndex < columnWidths.count {
                let columnWidth = columnWidths[columnIndex]
                let inner = columnWidth - margin
                var cellX = x + margin / 2
                switch cell.alignment {
                case .center: cellX += max(inner - cell.block.size.width, 0) / 2
                case .right: cellX += max(inner - cell.block.size.width, 0)
                default: break
                }
                let cellY = y + (row.baseline - cell.block.topToFirstBaseline)
                cell.block.draw(in: ctx, topLeft: CGPoint(x: cellX, y: cellY),
                                canvasHeight: canvasHeight)
                x += columnWidth
            }
            y += row.height + margin / 2
            if rowIndex < rows.count - 1 {
                let rect = CGRect(x: topLeft.x, y: canvasHeight - y - separatorHeight,
                                  width: totalSize.width, height: separatorHeight)
                ctx.saveGState()
                ctx.setFillColor(separatorColor.cgColor)
                ctx.fill(rect)
                ctx.restoreGState()
                y += separatorHeight
            }
        }
    }

    public var drawnLinks: [TextBlock.LinkBox] {
        rows.flatMap { $0.cells.flatMap(\.block.drawnLinks) }
    }
}

// MARK: - Block formula

/// A `$$…$$` formula on lines of its own, rendered as vector artwork.
public final class MathSlideNode: SlideNode {
    public let kind: NodeKind = .paragraph
    public let referenceFontSize: CGFloat
    private let image: SVGImage
    private let drawSize: CGSize
    private let color: ColorValue
    private let alignment: TextAlign
    private let availableWidth: CGFloat

    public init(image: SVGImage, drawSize: CGSize, color: ColorValue,
                alignment: TextAlign, availableWidth: CGFloat, referenceFontSize: CGFloat) {
        self.image = image
        self.drawSize = drawSize
        self.color = color
        self.alignment = alignment
        self.availableWidth = availableWidth
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { CGSize(width: availableWidth, height: drawSize.height) }
    // The formula has no baseline in the textual sense: the box is all there is.
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { drawSize.height }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        var x = topLeft.x
        switch alignment {
        case .center: x += max(availableWidth - drawSize.width, 0) / 2
        case .right: x += max(availableWidth - drawSize.width, 0)
        default: break
        }
        let rect = CGRect(x: x, y: canvasHeight - topLeft.y - drawSize.height,
                          width: drawSize.width, height: drawSize.height)
        image.draw(in: ctx, rect: rect, color: color.cgColor)
    }
}

// MARK: - Embedded PDF page

/// Draws a PDF page inside the slide: this is how Mermaid diagrams get in,
/// since WebKit hands them over already in vector form.
public final class PDFPageSlideNode: SlideNode {
    public let kind: NodeKind = .image
    public let referenceFontSize: CGFloat
    private let page: CGPDFPage
    private let drawSize: CGSize
    private let alignment: TextAlign
    private let availableWidth: CGFloat

    public init?(pdf data: Data, drawSize: CGSize, alignment: TextAlign,
                 availableWidth: CGFloat, referenceFontSize: CGFloat) {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        self.page = page
        self.drawSize = drawSize
        self.alignment = alignment
        self.availableWidth = availableWidth
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { CGSize(width: availableWidth, height: drawSize.height) }
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { drawSize.height }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return }
        var x = topLeft.x
        switch alignment {
        case .center: x += max(availableWidth - drawSize.width, 0) / 2
        case .right: x += max(availableWidth - drawSize.width, 0)
        default: break
        }
        ctx.saveGState()
        ctx.translateBy(x: x, y: canvasHeight - topLeft.y - drawSize.height)
        ctx.scaleBy(x: drawSize.width / box.width, y: drawSize.height / box.height)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.drawPDFPage(page)
        ctx.restoreGState()
    }
}

// MARK: - Foreground image

public final class ImageSlideNode: SlideNode {
    public let kind: NodeKind = .image
    public let referenceFontSize: CGFloat
    private let image: CGImage?
    private let drawSize: CGSize
    private let cornerRadius: CGFloat
    private let placeholderColor: ColorValue

    public init(image: CGImage?, drawSize: CGSize, cornerRadius: CGFloat,
                placeholderColor: ColorValue, referenceFontSize: CGFloat) {
        self.image = image
        self.drawSize = drawSize
        self.cornerRadius = cornerRadius
        self.placeholderColor = placeholderColor
        self.referenceFontSize = referenceFontSize
    }

    public var size: CGSize { drawSize }
    public var topToCapHeight: CGFloat { 0 }
    public var topToLastBaseline: CGFloat { drawSize.height }
    public var bottomUnusedSpace: CGFloat { 0 }

    public func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {
        let rect = CGRect(x: topLeft.x, y: canvasHeight - topLeft.y - drawSize.height,
                          width: drawSize.width, height: drawSize.height)
        ctx.saveGState()
        if cornerRadius > 0 {
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: cornerRadius,
                               cornerHeight: cornerRadius, transform: nil))
            ctx.clip()
        }
        if let image {
            ctx.draw(image, in: rect)
        } else {
            ctx.setFillColor(placeholderColor.cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
    }
}

/// A placeholder used to query the spacing rules between two groups, when only
/// the kind of the preceding node matters.
final class KindOnlyNode: SlideNode {
    let kind: NodeKind
    let referenceFontSize: CGFloat
    init(kind: NodeKind, referenceFontSize: CGFloat) {
        self.kind = kind
        self.referenceFontSize = referenceFontSize
    }
    var size: CGSize { .zero }
    var topToCapHeight: CGFloat { 0 }
    var topToLastBaseline: CGFloat { 0 }
    var bottomUnusedSpace: CGFloat { 0 }
    func draw(in ctx: CGContext, topLeft: CGPoint, canvasHeight: CGFloat) {}
}
