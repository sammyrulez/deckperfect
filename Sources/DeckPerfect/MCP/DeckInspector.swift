import Foundation
import CoreGraphics

/// The inspection tools' view of a deck: titles, build steps, warnings,
/// semantic content and layout, all in JSON.
enum DeckInspector {

    // MARK: - Titles and builds

    /// The text of the first heading of the slide, or `nil` when it has none.
    static func title(of slide: Slide) -> String? {
        for block in slide.foreground {
            if case .header(_, _, let content) = block {
                let text = content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return nil
    }

    // MARK: - Warnings

    /// The per-slide analysis: the layout of the final step and the warnings,
    /// with the same wording as the PDF path.
    struct SlideAnalysis {
        var layout: SlideLayoutResult
        var warnings: [String]
    }

    /// Lays out every slide (the requested ones, or all) one at a time, and
    /// attributes images and fonts to the slide that asked for them by diffing
    /// the loaders' reports around each layout.
    static func analyse(_ context: DeckContext, slides: [Int]) -> [Int: SlideAnalysis] {
        let deck = context.deck
        let rasterizer = SlideRasterizer(deck: deck, resolver: context.resolver,
                                         images: context.images, forceAutoscale: false)
        let defined = Set(deck.slides.flatMap(\.anchors))
        var out: [Int: SlideAnalysis] = [:]

        for index in slides {
            let slide = deck.slides[index]
            let missingBefore = context.images.report.missing.count
            let unsupportedBefore = context.images.report.unsupported.count
            // Fonts are recorded once per name for the whole resolver: resetting
            // it per slide is what lets every slide report its own.
            FontResolver.shared.reset()

            // Build steps never change the metrics: the final step says it all.
            let result = rasterizer.layout(slideIndex: index, step: slide.buildStepCount - 1)
            var warnings: [String] = []

            if result.overflow > 1 {
                warnings.append(result.autoscaleEnabled
                    ? "the content overflows by \(Int(result.overflow.rounded())) pt even after autoscale"
                    : "the content overflows by \(Int(result.overflow.rounded())) pt (autoscale off)")
            }
            for name in internalLinks(of: slide) where !defined.contains(name) {
                warnings.append("internal link with no destination: «#\(name)»"
                                + " — no slide declares <a name=\"\(name)\"/>")
            }
            let missing = Array(Set(context.images.report.missing.dropFirst(missingBefore))).sorted()
            if !missing.isEmpty { warnings.append("images not found: \(missing.joined(separator: ", "))") }
            let unsupported = Array(Set(context.images.report.unsupported.dropFirst(unsupportedBefore))).sorted()
            if !unsupported.isEmpty {
                warnings.append("unsupported resources: \(unsupported.joined(separator: ", "))")
            }
            for resolution in FontResolver.shared.reportResolutions() {
                let how = resolution.isGenericFallback
                    ? "system font (no known substitute)"
                    : "\(resolution.resolved)\(resolution.origin.map { " — \($0.label)" } ?? "")"
                warnings.append("font not installed \(resolution.requested) → \(how)")
            }
            out[index] = SlideAnalysis(layout: result, warnings: warnings)
        }
        return out
    }

    /// Warnings about the whole document: directives, theme, engines. The
    /// engines are asked after the layout, when they have run.
    static func documentWarnings(_ context: DeckContext) -> [String] {
        context.warnings
            + DeckPerfect.engineWarnings(for: context.deck).map(\.message)
            + context.deck.warnings
            + context.deck.presentationWarnings
    }

    /// The `#name` targets of the links on the slide.
    static func internalLinks(of slide: Slide) -> [String] {
        var out: [String] = []
        func walk(_ inlines: [Inline]) {
            for inline in inlines {
                switch inline {
                case .link(let children, let url):
                    if url.hasPrefix("#"), url.count > 1 { out.append(String(url.dropFirst())) }
                    walk(children)
                case .strong(let c), .emphasis(let c), .strikethrough(let c):
                    walk(c)
                default:
                    break
                }
            }
        }
        for group in slide.foreground.flatMap(\.inlines) { walk(group) }
        for note in slide.footnotes { walk(note.content) }
        var seen: Set<String> = []
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: - Content

    static func inlines(_ inlines: [Inline]) -> JSON {
        .array(inlines.map(inline))
    }

    private static func inline(_ inline: Inline) -> JSON {
        switch inline {
        case .text(let s): return ["type": "text", "text": .string(s)]
        case .strong(let c): return ["type": "strong", "children": inlines(c)]
        case .emphasis(let c): return ["type": "emphasis", "children": inlines(c)]
        case .strikethrough(let c): return ["type": "strikethrough", "children": inlines(c)]
        case .code(let s): return ["type": "code", "text": .string(s)]
        case .link(let c, let url): return ["type": "link", "url": .string(url), "children": inlines(c)]
        case .image(let ref): return ["type": "image", "url": .string(ref.url), "alt": .string(ref.alt)]
        case .footnoteReference(let name): return ["type": "footnoteReference", "name": .string(name)]
        case .lineBreak: return ["type": "lineBreak"]
        case .math(let tex): return ["type": "math", "tex": .string(tex)]
        case .anchor(let name): return ["type": "anchor", "name": .string(name)]
        }
    }

    private static func text(_ content: [Inline]) -> JSON {
        .string(content.plainText)
    }

    static func image(_ ref: ImageRef) -> JSON {
        .compact([
            "url": .string(ref.url),
            "alt": .string(ref.alt),
            "placement": .string("\(ref.placement)"),
            "fit": .bool(ref.fit),
            "filtered": .bool(ref.filtered),
            "original": .bool(ref.original),
            "scalePercent": ref.scalePercent.map { .number($0) },
            "opacity": ref.opacity.map { .number($0) },
            "cornerRadius": ref.cornerRadius.map { .number($0) },
        ])
    }

    static func block(_ block: Block) -> JSON {
        switch block {
        case .header(let level, let fit, let content):
            return ["type": "heading", "level": .int(level), "fit": .bool(fit),
                    "text": text(content), "inlines": inlines(content)]
        case .paragraph(let content):
            return ["type": "paragraph", "text": text(content), "inlines": inlines(content)]
        case .list(let list):
            return ["type": "list", "ordered": .bool(list.ordered),
                    "items": .array(list.items.map { item in
                        .compact([
                            "level": .int(item.level),
                            "number": item.ordered ? .int(item.number) : nil,
                            "text": text(item.content),
                            "inlines": inlines(item.content),
                        ])
                    })]
        case .code(let code):
            return .compact([
                "type": "code",
                "language": code.language.map { .string($0) },
                "title": code.title.map { .string($0) },
                "lineCount": .int(code.lines.count),
                "source": .string(code.lines.joined(separator: "\n")),
                "showsLineNumbers": .bool(code.showsLineNumbers),
                "highlightedLines": .array(code.highlightedLines.sorted().map { .int($0) }),
                "highlightSteps": code.highlightSteps.isEmpty ? nil
                    : .array(code.highlightSteps.map { .array($0.sorted().map { .int($0) }) }),
            ])
        case .quote(let quote):
            return .compact(["type": "quote", "text": text(quote.content), "inlines": inlines(quote.content),
                             "author": quote.author.map(text)])
        case .table(let table):
            return ["type": "table",
                    "header": .array(table.header.map(text)),
                    "rows": .array(table.rows.map { .array($0.map(text)) }),
                    "alignments": .array(table.alignments.map { .string("\($0)") })]
        case .rule: return ["type": "rule"]
        case .image(let ref):
            var out = image(ref)
            out.set("type", "image")
            return out
        case .footnote(let note): return ["type": "footnote", "name": .string(note.name), "text": text(note.content)]
        case .math(let tex): return ["type": "math", "tex": .string(tex)]
        case .mermaid(let diagram):
            return .compact(["type": "mermaid", "definition": .string(diagram.definition),
                             "description": diagram.description.map { .string($0) }])
        case .plot(let diagram):
            return .compact(["type": "plot", "definition": .string(diagram.definition),
                             "description": diagram.description.map { .string($0) }])
        case .qr(let code):
            return .compact(["type": "qr", "definition": .string(code.definition),
                             "description": code.description.map { .string($0) }])
        case .presenterNote(let content): return ["type": "presenterNote", "text": text(content)]
        case .columnBreak: return ["type": "columnBreak"]
        case .endColumns: return ["type": "endColumns"]
        }
    }

    static func options(_ o: SlideOptions) -> JSON {
        func color(_ c: ColorValue?) -> JSON? { c.map { .string($0.hexString) } }
        return .compact([
            "autoscale": o.autoscale.map { .bool($0) },
            "buildLists": o.buildLists.map { .bool($0) },
            "slideNumbers": o.displaySlideNumber.map { .bool($0) },
            "slideCount": o.displaySlideCount.map { .bool($0) },
            "hideFooter": o.hideFooter.map { .bool($0) },
            "footer": o.footerText.map { .string($0) },
            "backgroundColor": color(o.backgroundColor),
            "textColor": color(o.textColor),
            "headerColor": color(o.headerColor),
            "quoteColor": color(o.quoteColor),
            "linkColor": color(o.linkColor),
            "codeBackground": color(o.codeBackground),
            "headerVerticalAlignment": o.headerVerticalAlignment.map { .string($0.rawValue) },
            "codeLanguage": o.defaultCodeLanguage.map { .string($0) },
            "listBulletCharacter": o.listBulletCharacter.map { .string($0) },
            "uniformColumnScaling": o.uniformColumnScaling.map { .bool($0) },
            "slideTransition": o.slideTransition.map { .string(transitionName($0)) },
        ])
    }

    private static func transitionName(_ t: SlideTransition) -> String {
        "\(t.kind)(\(JSON.format(t.duration)))"
    }

    /// What each build step shows: the list items revealed so far and the
    /// highlighted lines of every code block.
    static func buildSteps(_ slide: Slide) -> JSON {
        .array((0..<slide.buildStepCount).map { step in
            let state = slide.atBuildStep(step)
            var visible = 0
            var total = 0
            var code: [JSON] = []
            for block in state.foreground {
                switch block {
                case .list(let list):
                    total += list.items.count
                    visible += list.items.filter { !$0.isHidden }.count
                case .code(let c):
                    code.append(.array(c.highlightedLines.sorted().map { .int($0) }))
                default: break
                }
            }
            return .compact([
                "buildStepIndex": .int(step),
                "visibleListItems": total > 0 ? .int(visible) : nil,
                "totalListItems": total > 0 ? .int(total) : nil,
                "codeHighlightedLines": code.isEmpty ? nil : .array(code),
            ])
        })
    }

    static func content(of slide: Slide, number: Int) -> JSON {
        func group(_ g: ContentGroup) -> JSON {
            switch g {
            case .full(let blocks):
                return ["type": "full", "blocks": .array(blocks.map(block))]
            case .columns(let columns):
                return ["type": "columns", "columns": .array(columns.map { .array($0.map(block)) })]
            }
        }
        let showsFooter = !(slide.options.hideFooter ?? false) && !(slide.options.footerText?.isEmpty ?? true)
        return .compact([
            "slideNumber": .int(number),
            "title": title(of: slide).map { .string($0) },
            "groups": .array(slide.groups.map(group)),
            "backgroundImages": .array(slide.backgroundImages.map(image)),
            "splitImages": .array(slide.splitImages.map(image)),
            "footnotes": .array(slide.footnotes.map { ["name": .string($0.name), "text": text($0.content)] }),
            "presenterNotes": .array(slide.presenterNotes.map(text)),
            "footer": showsFooter ? .string(slide.options.footerText ?? "") : nil,
            "anchors": .array(slide.anchors.map { .string($0) }),
            "options": options(slide.options),
            "buildStepCount": .int(slide.buildStepCount),
            "buildSteps": buildSteps(slide),
        ])
    }

    // MARK: - Layout

    static func frame(_ rect: CGRect) -> JSON {
        func round(_ v: CGFloat) -> JSON { .number((Double(v) * 10).rounded() / 10) }
        return ["x": round(rect.minX), "y": round(rect.minY),
                "width": round(rect.width), "height": round(rect.height)]
    }

    static func kindName(_ kind: NodeKind) -> String {
        switch kind {
        case .header(let level): return "heading\(level)"
        case .paragraph: return "paragraph"
        case .list: return "list"
        case .code: return "code"
        case .quote: return "quote"
        case .quoteAuthor: return "quoteAuthor"
        case .table: return "table"
        case .rule: return "rule"
        case .image: return "image"
        case .footnote: return "footnote"
        }
    }

    static func layout(_ result: SlideLayoutResult, includeNodes: Bool) -> JSON {
        func nodes(_ placed: [PlacedNode]) -> JSON {
            .array(placed.map { item in
                ["kind": .string(kindName(item.node.kind)),
                 "frame": frame(CGRect(origin: item.origin, size: item.node.size))]
            })
        }
        return .compact([
            "contentFits": .bool(result.overflow <= 1),
            "wasShrunkToFit": .bool(result.didAutoscale && result.appliedScale < 1),
            "autoscale": .bool(result.autoscaleEnabled),
            "appliedScale": .number((Double(result.appliedScale) * 1000).rounded() / 1000),
            "overflowPoints": .number((Double(max(result.overflow, 0)) * 10).rounded() / 10),
            "size": ["width": .number(Double(result.size.width)), "height": .number(Double(result.size.height))],
            "backgroundColor": .string(result.backgroundColor.hexString),
            "contentNodes": includeNodes ? nodes(result.content) : nil,
            "chromeNodes": includeNodes ? nodes(result.chrome) : nil,
            "images": includeNodes ? .array(result.backgroundImages.map { frame($0.rect) }) : nil,
        ])
    }
}
