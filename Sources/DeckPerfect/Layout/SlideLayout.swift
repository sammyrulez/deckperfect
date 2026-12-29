import Foundation
import CoreGraphics

public struct PlacedNode {
    public var node: SlideNode
    /// The top-left origin, in slide coordinates (y downwards).
    public var origin: CGPoint
}

public struct PlacedImage {
    public var image: CGImage?
    public var rect: CGRect
    /// The theme filter to apply, already resolved with the colours of the variant.
    public var filter: ThemeImageFilter?
    /// The modifiers written in the alternative text of the image.
    public var modifiers = ImageModifiers()
    /// `alpha(...)`: the opacity to draw the image with.
    public var opacity: Double?
    public var cornerRadius: CGFloat
    public var placeholder: ColorValue

    public var filtered: Bool { filter != nil || !modifiers.isEmpty }
}

public struct SlideLayoutResult {
    public var size: CGSize
    public var backgroundColor: ColorValue
    /// The theme's gradient, drawn over the colour; `nil` when the slide sets its own colour.
    public var backgroundGradient: BackgroundGradient?
    public var backgroundImages: [PlacedImage] = []
    public var content: [PlacedNode] = []
    public var chrome: [PlacedNode] = []
    public var appliedScale: CGFloat = 1
    public var overflow: CGFloat = 0
    public var didAutoscale = false
    /// Whether the slide had autoscale on: it tells «overflows even after
    /// autoscale» apart from «overflows with autoscale off» for whoever reads
    /// only the result, without the `SlideLayout` that produced it.
    public var autoscaleEnabled = false
}

/// Lays out a slide, in sequence: containers → images → foreground views →
/// vertical fit → centring → footer and notes.
public struct SlideLayout {
    public let slide: Slide
    public let sheet: Stylesheet
    public let deck: DeckOptions
    public let images: ImageLoader
    public let totalSlides: Int

    private let layoutProvider: LayoutDescriptorsProvider
    private let builder: NodeBuilder

    /// The tolerance and the factor of the autoscale bisection (`0.5`, `1.0`).
    private static let bisectionFactor: CGFloat = 0.5
    private static let tolerance: CGFloat = 1.0
    private static let maxIterations = 40

    public init(slide: Slide, sheet: Stylesheet, deck: DeckOptions,
                images: ImageLoader, totalSlides: Int) {
        self.slide = slide
        self.sheet = sheet
        self.deck = deck
        self.images = images
        self.totalSlides = totalSlides
        self.layoutProvider = LayoutTypeIdentifier(identifier: sheet.layoutIdentifier).provider
        self.builder = NodeBuilder(sheet: sheet, options: slide.options, deck: deck,
                                   images: images, layout: layoutProvider)
    }

    public var autoscaleEnabled: Bool { slide.options.autoscale ?? false }

    // MARK: - Entry point

    public func layout() -> SlideLayoutResult {
        let size = deck.aspectRatio.size
        var result = SlideLayoutResult(size: size,
                                       backgroundColor: slide.options.backgroundColor
                                           ?? sheet.backgroundColor)
        result.autoscaleEnabled = autoscaleEnabled

        if ProcessInfo.processInfo.environment["DECKPERFECT_DEBUG"] != nil {
            FileHandle.standardError.write(Data(
                "slide \(slide.index) insets=\(sheet.contentInsets) layout=\(sheet.layoutIdentifier) groups=\(slide.groups.count)\n".utf8))
        }
        result.backgroundImages = backgroundPlacements(in: size)
        // The theme's own background — gradient and picture — gives way to a
        // slide that sets its colour or its pictures.
        if slide.options.backgroundColor == nil {
            result.backgroundGradient = sheet.backgroundGradient
            if slide.backgroundImages.isEmpty, let url = sheet.backgroundImage {
                let ref = ImageRef(url: url.path, alt: "")
                if let image = images.image(for: ref) {
                    result.backgroundImages.insert(
                        PlacedImage(image: image, rect: CGRect(origin: .zero, size: size), filter: nil,
                                    modifiers: ref.modifiers, opacity: nil, cornerRadius: 0,
                                    placeholder: sheet.backgroundColor), at: 0)
                }
            }
        }
        let chrome = chromeNodes(in: size)
        result.chrome = chrome.placed

        let area = contentArea(in: size, blockedBottom: chrome.blockedBottom)

        // Natural pass (scale 1)
        var pass = contentPass(area: area, scale: 1)
        result.appliedScale = 1
        result.overflow = pass.overflow

        if pass.overflow > SlideLayout.tolerance, autoscaleEnabled, pass.naturalHeight > 0 {
            let fitted = autoscale(area: area, naturalHeight: pass.naturalHeight)
            pass = fitted.pass
            result.appliedScale = fitted.scale
            result.overflow = fitted.pass.overflow
            result.didAutoscale = true
        }

        result.content = pass.placed
        if ProcessInfo.processInfo.environment["DECKPERFECT_DEBUG"] != nil {
            for item in pass.placed {
                FileHandle.standardError.write(Data("   node \(item.node.kind) origin=\(item.origin) size=\(item.node.size)\n".utf8))
            }
        }
        return result
    }

    // MARK: - Autoscale: bisection on the total height

    private func autoscale(area: CGRect, naturalHeight: CGFloat)
        -> (pass: ContentPass, scale: CGFloat) {
        var low: CGFloat = 0
        var high = naturalHeight
        var bestScale: CGFloat = 0.1
        var bestPass = contentPass(area: area, scale: bestScale)
        var iterations = 0

        while iterations < SlideLayout.maxIterations {
            iterations += 1
            guard high - low > SlideLayout.tolerance else { break }
            let mid = (high - low) * SlideLayout.bisectionFactor + low
            let scale = max(mid / naturalHeight, 0.05)
            let pass = contentPass(area: area, scale: scale)
            if abs(pass.overflow) <= SlideLayout.tolerance {
                return (pass, scale)
            }
            if pass.overflow <= 0 {
                low = mid
                bestScale = scale
                bestPass = pass
            } else {
                high = mid
            }
        }
        return (bestPass, bestScale)
    }

    // MARK: - One layout pass

    private struct ContentPass {
        var placed: [PlacedNode]
        var naturalHeight: CGFloat
        var overflow: CGFloat
    }

    private func contentPass(area: CGRect, scale: CGFloat) -> ContentPass {
        var placed: [PlacedNode] = []
        var contentRect = area

        // Footnotes take the bottom of the area and shrink it.
        if !slide.footnotes.isEmpty {
            let nodes = builder.nodes(for: slide.footnotes.map { Block.footnote($0) },
                                      width: area.width, scale: scale)
            let stack = stackVertically(nodes)
            let top = area.maxY - stack.height
            for item in stack.items {
                placed.append(PlacedNode(node: item.node,
                                         origin: CGPoint(x: area.minX + item.x, y: top + item.y)))
            }
            contentRect.size.height -= stack.height + sheet.style(.footnote).size * scale
        }

        // Each group is laid out below the previous one; a column group takes
        // its own tallest height.
        var laid: [(node: SlideNode, x: CGFloat, y: CGFloat)] = []
        var cursor: CGFloat = 0
        var previousGroupKind: NodeKind?

        for group in slide.groups {
            switch group {
            case .full(let blocks):
                let nodes = builder.nodes(for: blocks, width: contentRect.width, scale: scale)
                guard !nodes.isEmpty else { continue }
                cursor += leadingGap(previous: previousGroupKind, next: nodes[0])
                let stack = stackVertically(nodes)
                for item in stack.items { laid.append((item.node, 0, cursor + item.y)) }
                cursor += stack.height
                previousGroupKind = nodes.last?.kind

            case .columns(let columns):
                let count = max(columns.count, 1)
                let gutter = sheet.contentInsets.left * 0.6
                let columnWidth = (contentRect.width - gutter * CGFloat(count - 1)) / CGFloat(count)
                var tallest: CGFloat = 0
                var leading: CGFloat = 0
                var staged: [(SlideNode, CGFloat, CGFloat)] = []

                for (index, blocks) in columns.enumerated() {
                    let nodes = builder.nodes(for: blocks, width: columnWidth, scale: scale)
                    guard !nodes.isEmpty else { continue }
                    leading = max(leading, leadingGap(previous: previousGroupKind, next: nodes[0]))
                    let stack = stackVertically(nodes)
                    let x = (columnWidth + gutter) * CGFloat(index)
                    for item in stack.items { staged.append((item.node, x, item.y)) }
                    tallest = max(tallest, stack.height)
                }
                cursor += leading
                for item in staged { laid.append((item.0, item.1, cursor + item.2)) }
                cursor += tallest
                previousGroupKind = nil
            }
        }

        let used = cursor
        let offsetY = verticalOffset(for: used, in: contentRect, nodeCount: laid.count)
        for item in laid {
            placed.append(PlacedNode(node: item.node,
                                     origin: CGPoint(x: contentRect.minX + item.x,
                                                     y: contentRect.minY + offsetY + item.y)))
        }

        return ContentPass(placed: placed,
                           naturalHeight: used / max(scale, 0.0001),
                           overflow: used - contentRect.height)
    }

    /// The space between two consecutive groups.
    private func leadingGap(previous: NodeKind?, next: SlideNode) -> CGFloat {
        guard let previous else { return 0 }
        return layoutProvider.spacing(from: KindOnlyNode(kind: previous,
                                                         referenceFontSize: next.referenceFontSize),
                                      to: next)
    }

    // MARK: - Stacking with optical spacing

    private struct StackItem {
        var node: SlideNode
        var x: CGFloat
        var y: CGFloat
    }

    private struct Stack {
        var items: [StackItem]
        var height: CGFloat
    }

    /// The distance between two nodes is measured from the baseline of the last
    /// line of the first to the cap-height of the first line of the second.
    private func stackVertically(_ nodes: [SlideNode]) -> Stack {
        guard !nodes.isEmpty else { return Stack(items: [], height: 0) }
        var tops: [CGFloat] = []
        // The first node aligns its own cap-height to y = 0: the box spills
        // just above, as an optical layout should.
        tops.append(-nodes[0].topToCapHeight)

        for index in 1..<nodes.count {
            let previous = nodes[index - 1]
            let current = nodes[index]
            let gap = layoutProvider.spacing(from: previous, to: current)
            tops.append(tops[index - 1] + previous.topToLastBaseline + gap - current.topToCapHeight)
        }

        let items = zip(nodes, tops).map { StackItem(node: $0, x: 0, y: $1) }
        let bottom = (tops.last ?? 0) + (nodes.last?.opticalHeight ?? 0)
        return Stack(items: items, height: max(bottom, 0))
    }

    // MARK: - Area, columns, centring

    private func contentArea(in size: CGSize, blockedBottom: CGFloat) -> CGRect {
        var rect = CGRect(x: sheet.contentInsets.left,
                          y: sheet.contentInsets.top,
                          width: size.width - sheet.contentInsets.left - sheet.contentInsets.right,
                          height: size.height - sheet.contentInsets.top - sheet.contentInsets.bottom)
        rect.size.height -= blockedBottom

        // Split images: the content takes the other half.
        if let split = slide.splitImages.first {
            let half = size.width / 2
            if split.placement == .left {
                rect.origin.x = half + sheet.contentInsets.left
            }
            rect.size.width = half - sheet.contentInsets.left - sheet.contentInsets.right
        }
        return rect
    }

    /// The centring rule: the content is centred when it is a single block, when
    /// it is headers only, when it is a quote only, or when there is a medium.
    private func verticalOffset(for usedHeight: CGFloat, in area: CGRect,
                                nodeCount: Int) -> CGFloat {
        if let alignment = slide.options.headerVerticalAlignment {
            switch alignment {
            case .top: return 0
            case .center: return max((area.height - usedHeight) / 2, 0)
            case .bottom: return max(area.height - usedHeight, 0)
            }
        }
        guard layoutProvider.prefersVerticalCentering else { return 0 }
        let canCenter = slide.hasOnlyHeaders || slide.hasOnlyQuote
            || nodeCount <= 1
            || !slide.splitImages.isEmpty
            || !slide.backgroundImages.isEmpty
        guard canCenter else { return 0 }
        return max((area.height - usedHeight) / 2, 0)
    }

    // MARK: - Backgrounds

    private func backgroundPlacements(in size: CGSize) -> [PlacedImage] {
        var out: [PlacedImage] = []
        let radius = CGFloat(deck.imageCornerRadius ?? 0)

        // Background images: one fills everything, several split into columns.
        let backgrounds = slide.backgroundImages
        if !backgrounds.isEmpty {
            let width = size.width / CGFloat(backgrounds.count)
            for (index, ref) in backgrounds.enumerated() {
                let rect = CGRect(x: width * CGFloat(index), y: 0, width: width, height: size.height)
                out.append(placedImage(ref, rect: rect, cornerRadius: 0))
            }
        }

        // Split images.
        for ref in slide.splitImages {
            let half = size.width / 2
            let rect = CGRect(x: ref.placement == .left ? 0 : half, y: 0,
                              width: half, height: size.height)
            out.append(placedImage(ref, rect: rect, cornerRadius: radius))
        }
        return out
    }

    /// Decides whether to filter an image, and with what.
    ///
    /// The theme filter is applied when there is text over the image — it is
    /// what makes it legible — or when the author writes `filtered`. `original`
    /// turns it off, and an explicit modifier (`bn`, `vivid`, `sepia(…)`, …)
    /// replaces it outright.
    private func placedImage(_ ref: ImageRef, rect: CGRect, cornerRadius: CGFloat) -> PlacedImage {
        var filter: ThemeImageFilter?
        if !ref.original, !ref.modifiers.replacesThemeFilter {
            let wantsFilter = ref.filtered || !slide.foreground.isEmpty
            if wantsFilter { filter = sheet.imageFilter }
        }
        return PlacedImage(image: images.image(for: ref), rect: rect,
                           filter: filter, modifiers: ref.modifiers,
                           opacity: ref.opacity,
                           cornerRadius: ref.cornerRadius.map { CGFloat($0) } ?? cornerRadius,
                           placeholder: sheet.tableSeparatorColor)
    }

    // MARK: - Footer and slide number

    private func chromeNodes(in size: CGSize) -> (placed: [PlacedNode], blockedBottom: CGFloat) {
        var placed: [PlacedNode] = []
        var blocked: CGFloat = 0
        let attributedBuilder = AttributedBuilder(sheet: sheet, scale: 1)
        let insets = sheet.footerInsets

        // With a split image the chrome stays in the content half, or it would
        // end up illegible over the photo.
        var leftEdge = insets.left
        var rightEdge = size.width - insets.right
        if let split = slide.splitImages.first {
            if split.placement == .left { leftEdge = size.width / 2 + insets.left }
            else { rightEdge = size.width / 2 - insets.right }
        }
        let available = max(rightEdge - leftEdge, 1)

        let showFooter = !(slide.options.hideFooter ?? false)
        if showFooter, let footerText = slide.options.footerText, !footerText.isEmpty {
            let style = sheet.style(.footer)
            let paragraph = attributedBuilder.paragraphStyle(for: style)
            let nodes = InlineParser().parse(footerText)
            let string = attributedBuilder.build(nodes, base: .footer, paragraph: paragraph)
            let block = TextBlock(attributed: string, width: available * 0.68)
            let node = TextSlideNode(kind: .paragraph, block: block, referenceFontSize: style.size)
            let y = size.height - insets.bottom - block.size.height
            placed.append(PlacedNode(node: node, origin: CGPoint(x: leftEdge, y: y)))
            blocked = max(blocked, block.size.height + insets.bottom + style.size * 0.8
                                   - sheet.contentInsets.bottom)
        }

        if slide.options.displaySlideNumber ?? false {
            let style = sheet.style(.slideNumber)
            var text = "\(slide.index)"
            if slide.options.displaySlideCount ?? false { text += "/\(totalSlides)" }
            var numberStyle = style
            numberStyle.alignment = .right
            let paragraph = attributedBuilder.paragraphStyle(for: numberStyle,
                                                             overrideAlignment: .right)
            let string = NSAttributedString(
                string: text,
                attributes: attributedBuilder.attributes(for: numberStyle, paragraph: paragraph))
            let block = TextBlock(attributed: string, width: available * 0.3)
            let node = TextSlideNode(kind: .paragraph, block: block, referenceFontSize: style.size)
            let y = size.height - insets.bottom - block.size.height
            placed.append(PlacedNode(node: node,
                                     origin: CGPoint(x: rightEdge - block.size.width, y: y)))
            blocked = max(blocked, block.size.height + insets.bottom + style.size * 0.8
                                   - sheet.contentInsets.bottom)
        }

        return (placed, max(blocked, 0))
    }
}
