import Foundation
import CryptoKit
import CoreGraphics

/// The state the tools share — open documents, theme library, documentation,
/// running presentation — and the tools themselves, grouped by area.
///
/// Names, parameters and semantics follow Deckset's own MCP server where they
/// make sense for deckperfect; where they differ the description says so.
final class MCPContext {
    let configuration: MCPServer.Configuration
    let documentation = DocumentationIndex.embedded
    let store = DocumentStore()
    let library: ThemeLibrary
    let presenter: PresentationController

    init(configuration: MCPServer.Configuration) {
        self.configuration = configuration
        self.library = ThemeLibrary(directory: configuration.themeLibraryDirectory)
        self.presenter = PresentationController(executableURL: configuration.executableURL)
    }

    func shutdown() {
        presenter.shutdown()
    }

    func allTools() -> [MCPTool] {
        appTools() + documentTools() + inspectionTools() + renderTools()
            + themeTools() + fontTools() + documentationTools() + presentationTools() + themePickerTools()
    }

    // MARK: - Shared helpers

    func document(_ arguments: JSON) throws -> OpenDocument {
        try store.document(arguments["documentID"]?.stringValue ?? "")
    }

    func context(for document: OpenDocument) throws -> DeckContext {
        try DeckContext.make(deck: document.deck, library: library,
                             requested: document.appliedTheme, requestedSource: "applied")
    }

    /// The pages of a slide range: 1-based start, limit, and the next start.
    func page(_ arguments: JSON, count: Int, defaultLimit: Int) throws -> (indices: [Int], next: Int?) {
        let start = arguments["startSlideNumber"]?.intValue ?? 1
        let limit = arguments["limit"]?.intValue ?? defaultLimit
        guard count > 0 else { return ([], nil) }
        guard start <= count else {
            throw ToolError("SLIDE_NOT_FOUND", "slide \(start) does not exist: the document has \(count)")
        }
        let end = min(start - 1 + limit, count)
        return (Array((start - 1)..<end), end < count ? end + 1 : nil)
    }

    func state(of document: OpenDocument) throws -> JSON {
        let context = try context(for: document)
        let session = presenter.session(for: document.id)
        let position = session?.position
        func positionJSON(_ p: PresentationPosition) -> JSON {
            ["slideNumber": .int(p.slide + 1), "buildStepIndex": .int(p.step)]
        }
        return .compact([
            "documentID": .string(document.id.uuidString),
            "path": .string(document.url.path),
            "name": .string(document.url.lastPathComponent),
            "revision": .string(document.revision),
            "slideCount": .int(document.deck.slides.count),
            "title": document.deck.options.title.map { .string($0) },
            "aspectRatio": .string(document.deck.options.aspectRatio.rawValue),
            "theme": context.themeJSON,
            "appliedTheme": document.appliedTheme.map {
                ["themeID": .string($0.id), "variantID": .string(String($0.variantIndex + 1))]
            },
            "presentation": .compact([
                "running": .bool(session != nil),
                "mode": session != nil ? "fullscreen" : nil,
                "position": positionJSON(position?.position ?? document.preview),
                "blackedOut": position.map { .bool($0.blacked) },
            ]),
        ])
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - App

    private func appTools() -> [MCPTool] {
        [MCPTool(
            name: "get_app_info",
            title: "App info",
            description: "Report deckperfect's version, the MCP protocol versions it speaks, the theme library"
                + " location, which external engines (MathJax, highlight.js, Mermaid, Observable Plot) are"
                + " installed, and whether presentations can be started. Opens nothing.",
            inputSchema: Schema.object([]),
            readOnly: true, idempotent: true,
            handler: { [unowned self] _ in
                func engine(_ c: EngineResources.Component) -> JSON { .bool(EngineResources.url(for: c) != nil) }
                let os = ProcessInfo.processInfo.operatingSystemVersion
                return ToolOutput(structured: [
                    "name": "deckperfect",
                    "version": .string(configuration.serverVersion),
                    "protocolVersions": .array(MCPServer.supportedProtocolVersions.map { .string($0) }),
                    "macOS": .string("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
                    "themeLibraryDirectory": .string(library.directory.path),
                    "workingDirectory": .string(configuration.workingDirectory.path),
                    "engines": [
                        "mathJax": engine(.mathJax),
                        "highlight": engine(.highlight),
                        "mermaid": engine(.mermaid),
                        "observablePlot": engine(.observablePlot),
                        "highlightStyles": engine(.highlightStyles),
                    ],
                    "presentationAvailable": .bool(configuration.executableURL != nil),
                    "presentationModes": ["fullscreen"],
                    "openDocuments": .int(store.all.count),
                    "tools": .array(allTools().map { .string($0.name) }),
                ])
            })]
    }

    // MARK: - Documents

    private func documentTools() -> [MCPTool] {
        [
            MCPTool(
                name: "open_document",
                title: "Open document",
                description: "Open a Markdown presentation by filesystem path in any folder. Absolute paths are"
                    + " used directly; relative paths use workingDirectory when supplied, otherwise the server's"
                    + " startup working directory. Returns the handle with its documentID. Opening the same file"
                    + " twice returns the same document. The file is re-read whenever it changes on disk.",
                inputSchema: Schema.object([
                    ("path", Schema.string("Path of the .md file.", minLength: 1)),
                    ("workingDirectory", Schema.string("Optional absolute directory for resolving a relative path.")),
                ], required: ["path"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    var base = configuration.workingDirectory
                    if let directory = arguments["workingDirectory"]?.stringValue {
                        guard directory.hasPrefix("/") || directory.hasPrefix("~") else {
                            throw ToolError("INVALID_ARGUMENTS", "workingDirectory must be absolute")
                        }
                        base = URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)
                    }
                    let (document, alreadyOpen) = try store.open(path: arguments["path"]!.stringValue!,
                                                                 workingDirectory: base)
                    var handle = try state(of: document)
                    handle.set("alreadyOpen", .bool(alreadyOpen))
                    return ToolOutput(structured: ["handle": handle])
                }),
            MCPTool(
                name: "close_document",
                title: "Close document",
                description: "Forget an open document. Refuses while it is being presented: stop the"
                    + " presentation first.",
                inputSchema: Schema.object([("documentID", Schema.documentID)], required: ["documentID"]),
                readOnly: false, idempotent: false,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    if presenter.session(for: document.id) != nil {
                        throw ToolError("PRESENTATION_RUNNING", "the document is being presented: stop it first")
                    }
                    store.close(document.id)
                    return ToolOutput(structured: ["closed": true, "documentID": .string(document.id.uuidString)])
                }),
            MCPTool(
                name: "get_document_state",
                title: "Document state",
                description: "Read an open document's path, revision, slide count, aspect ratio, effective theme"
                    + " (and where it comes from), applied theme and presentation state.",
                inputSchema: Schema.object([("documentID", Schema.documentID)], required: ["documentID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    ToolOutput(structured: try state(of: try document(arguments)))
                }),
        ]
    }

    // MARK: - Inspection

    private func inspectionTools() -> [MCPTool] {
        let revision = Schema.string("Reject the call when the document's revision differs.",
                                     pattern: "^[a-f0-9]{64}$")
        return [
            MCPTool(
                name: "inspect_slides",
                title: "Inspect slides",
                description: "Read per-slide titles (first heading), build step counts, presenter notes and current"
                    + " warnings — overflowing content, internal links with no destination, missing or"
                    + " unsupported images, fonts not installed — plus document-wide warnings (directives,"
                    + " theme, engines). Pages of up to 20 slides; follow nextSlideNumber.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("startSlideNumber", Schema.integer("First slide, 1-based (default 1).", minimum: 1)),
                    ("limit", Schema.integer("Slides per page (default 20).", minimum: 1, maximum: 20)),
                ], required: ["documentID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    let context = try context(for: document)
                    let (indices, next) = try page(arguments, count: document.deck.slides.count, defaultLimit: 20)
                    let analysis = DeckInspector.analyse(context, slides: indices)
                    let slides: [JSON] = indices.map { index in
                        let slide = document.deck.slides[index]
                        return .compact([
                            "slideNumber": .int(index + 1),
                            "title": DeckInspector.title(of: slide).map { .string($0) },
                            "buildStepCount": .int(slide.buildStepCount),
                            "presenterNoteCount": .int(slide.presenterNotes.count),
                            "warnings": .array((analysis[index]?.warnings ?? []).map { .string($0) }),
                        ])
                    }
                    return ToolOutput(structured: .compact([
                        "documentID": .string(document.id.uuidString),
                        "revision": .string(document.revision),
                        "slideCount": .int(document.deck.slides.count),
                        "documentWarnings": .array(DeckInspector.documentWarnings(context).map { .string($0) }),
                        "slides": .array(slides),
                        "nextSlideNumber": next.map { .int($0) },
                    ]))
                }),
            MCPTool(
                name: "inspect_slide_content",
                title: "Inspect slide content",
                description: "Read the semantic tree of one slide as deckperfect parsed it: content groups and"
                    + " columns, blocks with their text and inline structure, background and split images,"
                    + " footnotes, presenter notes, footer, effective slide options, and what every build step"
                    + " reveals. Does not lay out or render.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("slideNumber", Schema.integer("1-based slide number.", minimum: 1)),
                    ("expectedDocumentRevision", revision),
                ], required: ["documentID", "slideNumber"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    try document.check(expectedRevision: arguments["expectedDocumentRevision"]?.stringValue)
                    let number = arguments["slideNumber"]!.intValue!
                    let index = try document.slideIndex(number)
                    var content = DeckInspector.content(of: document.deck.slides[index], number: number)
                    content.set("documentRevision", .string(document.revision))
                    return ToolOutput(structured: content)
                }),
            MCPTool(
                name: "inspect_slide_layout",
                title: "Inspect slide layout",
                description: "Check the final build of each slide with deckperfect's layout: contentFits,"
                    + " wasShrunkToFit (autoscale), the applied scale and overflow in points, and the frames of"
                    + " the laid-out nodes in slide points (origin top-left, y downwards), with the effective"
                    + " theme and aspect ratio. Pages of up to 20 slides.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("startSlideNumber", Schema.integer("First slide, 1-based (default 1).", minimum: 1)),
                    ("limit", Schema.integer("Slides per page (default 20).", minimum: 1, maximum: 20)),
                    ("includeNodes", Schema.boolean("Include the node frames (default true).")),
                ], required: ["documentID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    let context = try context(for: document)
                    let (indices, next) = try page(arguments, count: document.deck.slides.count, defaultLimit: 20)
                    let includeNodes = arguments["includeNodes"]?.boolValue ?? true
                    let analysis = DeckInspector.analyse(context, slides: indices)
                    let slides: [JSON] = indices.compactMap { index in
                        guard let result = analysis[index] else { return nil }
                        var json = DeckInspector.layout(result.layout, includeNodes: includeNodes)
                        json = .object([("slideNumber", .int(index + 1))] + (json.objectValue ?? []))
                        return json
                    }
                    return ToolOutput(structured: .compact([
                        "documentID": .string(document.id.uuidString),
                        "revision": .string(document.revision),
                        "theme": context.themeJSON,
                        "aspectRatio": .string(document.deck.options.aspectRatio.rawValue),
                        "slides": .array(slides),
                        "nextSlideNumber": next.map { .int($0) },
                    ]))
                }),
            MCPTool(
                name: "read_slide_source",
                title: "Read slide source",
                description: "Read the complete Markdown of slides with their one-based inclusive line ranges in"
                    + " the file. Separators are excluded; the leading metadata (document directives) is"
                    + " returned separately. Defaults to one slide; pages of up to 20.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("startSlideNumber", Schema.integer("First slide, 1-based (default 1).", minimum: 1)),
                    ("limit", Schema.integer("Slides per page (default 1).", minimum: 1, maximum: 20)),
                    ("expectedDocumentRevision", revision),
                ], required: ["documentID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    try document.check(expectedRevision: arguments["expectedDocumentRevision"]?.stringValue)
                    guard let map = SlideSourceMap(source: document.source, deck: document.deck) else {
                        throw ToolError("SOURCE_UNMAPPED", "the slides of this document could not be matched to"
                                        + " lines of the file")
                    }
                    let (indices, next) = try page(arguments, count: document.deck.slides.count, defaultLimit: 1)
                    return ToolOutput(structured: .compact([
                        "documentID": .string(document.id.uuidString),
                        "documentRevision": .string(document.revision),
                        "metadata": map.metadata.map {
                            ["markdown": .string($0.markdown), "startLine": .int($0.startLine),
                             "endLine": .int($0.endLine)]
                        },
                        "slides": .array(indices.map { index in
                            let entry = map.entries[index]
                            return ["slideNumber": .int(index + 1), "markdown": .string(entry.markdown),
                                    "startLine": .int(entry.startLine), "endLine": .int(entry.endLine)]
                        }),
                        "nextSlideNumber": next.map { .int($0) },
                    ]))
                }),
        ]
    }

    // MARK: - Rendering

    private func imageContent(_ url: URL) -> JSON? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return ["type": "image", "data": .string(data.base64EncodedString()), "mimeType": "image/png"]
    }

    private func renderTools() -> [MCPTool] {
        let pixelWidth = Schema.integer("Width in pixels; the height follows the aspect ratio (both ≤ 8192).",
                                        minimum: 1, maximum: SlideExporter.maxPixels)
        let overwrite = Schema.boolean("Replace an existing output entirely (default false).")
        let includeImage = Schema.boolean("Also return the PNG inline as an image content block (default false).")
        let sourceRevision = Schema.string("Reject the call when the source revision differs.", minLength: 1)
        return [
            MCPTool(
                name: "render_markdown",
                title: "Render Markdown",
                description: "Render exactly one Markdown slide to PNG without a source file or document. The"
                    + " optional theme uses an exact theme ID and optional variant; otherwise a theme: directive"
                    + " in the Markdown or Plain applies. aspectRatio may be 16:9 (default) or 4:3. Relative"
                    + " assets need an existing absolute assetBaseDirectory. The outputDirectory is created and"
                    + " gets slide.png; its parent must exist.",
                inputSchema: Schema.object([
                    ("markdown", Schema.string("The Markdown of one slide (document directives allowed).",
                                               minLength: 1, maxLength: 262_144)),
                    ("pixelWidth", pixelWidth),
                    ("outputDirectory", Schema.string("Directory to create; relative paths use the server's"
                                                      + " working directory.", minLength: 1)),
                    ("overwrite", overwrite),
                    ("theme", Schema.object([
                        ("identifier", Schema.string("Theme ID from list_themes.", minLength: 1)),
                        ("variant", Schema.string("Variant ID (1-based number) or name.", minLength: 1)),
                    ], required: ["identifier"])),
                    ("aspectRatio", Schema.object([
                        ("width", Schema.integer("Width proportion.", minimum: 1, maximum: 10000)),
                        ("height", Schema.integer("Height proportion.", minimum: 1, maximum: 10000)),
                    ], required: ["width", "height"])),
                    ("assetBaseDirectory", Schema.string("Absolute directory relative image paths resolve against.")),
                    ("includeImage", includeImage),
                ], required: ["markdown", "pixelWidth", "outputDirectory"]),
                readOnly: false,
                handler: { [unowned self] arguments in try renderMarkdown(arguments) }),
            MCPTool(
                name: "render_slide",
                title: "Render slide",
                description: "Render one slide of an open document to PNG: the final frame by default, or the"
                    + " zero-based buildStepIndex. The outputDirectory is created (its parent must exist) and"
                    + " gets slide-NNN.png or slide-NNN-build-K.png.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("slideNumber", Schema.integer("1-based slide number.", minimum: 1)),
                    ("buildStepIndex", Schema.integer("0-based build step (default: the final one).", minimum: 0)),
                    ("pixelWidth", pixelWidth),
                    ("outputDirectory", Schema.string("Directory to create.", minLength: 1)),
                    ("overwrite", overwrite),
                    ("expectedSourceRevision", sourceRevision),
                    ("includeImage", includeImage),
                ], required: ["documentID", "slideNumber", "pixelWidth", "outputDirectory"]),
                readOnly: false,
                handler: { [unowned self] arguments in try renderSlide(arguments) }),
            MCPTool(
                name: "export_presentation",
                title: "Export presentation",
                description: "Export the slides of an open document as PNG images or as a vector PDF with one"
                    + " slide per page. Omit slideNumber for the whole deck; builds=all includes every build step"
                    + " in presentation order, otherwise final frames (at most 1000 frames). PNG requires"
                    + " pixelWidth and outputPath is a directory to create; PDF rejects pixelWidth and outputPath"
                    + " is the file. The parent must exist; nothing partial is ever published.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("format", Schema.string("png or pdf.", enum: ["png", "pdf"])),
                    ("outputPath", Schema.string("Directory (PNG) or file (PDF).", minLength: 1)),
                    ("slideNumber", Schema.integer("Export only this slide (1-based).", minimum: 1)),
                    ("builds", Schema.string("final (default) or all.", enum: ["final", "all"])),
                    ("pixelWidth", pixelWidth),
                    ("overwrite", overwrite),
                    ("expectedSourceRevision", sourceRevision),
                ], required: ["documentID", "format", "outputPath"]),
                readOnly: false,
                handler: { [unowned self] arguments in try export(arguments) }),
        ]
    }

    private func renderMarkdown(_ arguments: JSON) throws -> ToolOutput {
        let markdown = arguments["markdown"]!.stringValue!
        var baseURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("deckperfect-no-asset-directory", isDirectory: true)
        if let directory = arguments["assetBaseDirectory"]?.stringValue {
            let expanded = (directory as NSString).expandingTildeInPath
            var isDirectory: ObjCBool = false
            guard expanded.hasPrefix("/"),
                  FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw ToolError("INVALID_ASSET_DIRECTORY", "assetBaseDirectory must be an existing absolute"
                                + " directory: \(directory)")
            }
            baseURL = URL(fileURLWithPath: expanded, isDirectory: true)
        }
        var deck = DeckParser().parse(markdown, baseURL: baseURL)
        guard deck.slides.count == 1 else {
            throw ToolError("NOT_ONE_SLIDE", "render_markdown renders exactly one slide; the Markdown makes"
                            + " \(deck.slides.count)")
        }
        if let ratio = arguments["aspectRatio"] {
            let width = ratio["width"]!.intValue!, height = ratio["height"]!.intValue!
            func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
            let divisor = gcd(width, height)
            guard let aspect = AspectRatio(rawValue: "\(width / divisor):\(height / divisor)") else {
                throw ToolError("UNSUPPORTED_ASPECT_RATIO", "\(width):\(height) — deckperfect supports 16:9 and 4:3")
            }
            deck.options.aspectRatio = aspect
        }
        var requested: (id: String, variantIndex: Int)?
        if let theme = arguments["theme"] {
            let entry = try library.entry(id: theme["identifier"]!.stringValue!)
            requested = (entry.id, try ThemeLibrary.variantIndex(theme["variant"]?.stringValue, in: entry.document))
        }
        let context = try DeckContext.make(deck: deck, library: library, requested: requested,
                                           requestedSource: "argument", requestedWins: true)
        let destination = try SlideExporter.outputURL(arguments["outputDirectory"]!.stringValue!,
                                                      workingDirectory: configuration.workingDirectory)
        let analysis = DeckInspector.analyse(context, slides: [0])
        var size = CGSize.zero
        try SlideExporter.publish(destination, overwrite: arguments["overwrite"]?.boolValue ?? false,
                                  directory: true) { temporary in
            size = try SlideExporter.renderPNGs(context, frames: [(0, deck.slides[0].buildStepCount - 1)],
                                                pixelWidth: arguments["pixelWidth"]!.intValue!,
                                                names: ["slide.png"], into: temporary).size
        }
        let file = destination.appendingPathComponent("slide.png")
        let warnings = DeckInspector.documentWarnings(context) + (analysis[0]?.warnings ?? [])
        let output = ToolOutput(structured: [
            "path": .string(file.path),
            "outputDirectory": .string(destination.path),
            "pixelWidth": .int(Int(size.width)),
            "pixelHeight": .int(Int(size.height)),
            "aspectRatio": .string(deck.options.aspectRatio.rawValue),
            "theme": context.themeJSON,
            "warnings": .array(warnings.map { .string($0) }),
            "sourceRevision": .string(MCPContext.digest(markdown)),
        ])
        return withImage(output, file: file, arguments)
    }

    private func withImage(_ output: ToolOutput, file: URL, _ arguments: JSON) -> ToolOutput {
        var output = output
        if arguments["includeImage"]?.boolValue == true, let image = imageContent(file) {
            output.extraContent.append(image)
        }
        return output
    }

    private func renderSlide(_ arguments: JSON) throws -> ToolOutput {
        let document = try document(arguments)
        try document.check(expectedRevision: arguments["expectedSourceRevision"]?.stringValue)
        let index = try document.slideIndex(arguments["slideNumber"]!.intValue!)
        let slide = document.deck.slides[index]
        let requestedStep = arguments["buildStepIndex"]?.intValue
        if let requestedStep, requestedStep >= slide.buildStepCount {
            throw ToolError("BUILD_STEP_NOT_FOUND", "slide \(index + 1) has \(slide.buildStepCount) build"
                            + " step(s): buildStepIndex goes from 0 to \(slide.buildStepCount - 1)")
        }
        let step = requestedStep ?? slide.buildStepCount - 1
        let context = try context(for: document)
        let destination = try SlideExporter.outputURL(arguments["outputDirectory"]!.stringValue!,
                                                      workingDirectory: configuration.workingDirectory)
        let analysis = DeckInspector.analyse(context, slides: [index])
        let name = SlideExporter.fileName(slide: index, step: requestedStep)
        var size = CGSize.zero
        try SlideExporter.publish(destination, overwrite: arguments["overwrite"]?.boolValue ?? false,
                                  directory: true) { temporary in
            size = try SlideExporter.renderPNGs(context, frames: [(index, step)],
                                                pixelWidth: arguments["pixelWidth"]!.intValue!,
                                                names: [name], into: temporary).size
        }
        let file = destination.appendingPathComponent(name)
        let output = ToolOutput(structured: [
            "path": .string(file.path),
            "outputDirectory": .string(destination.path),
            "slideNumber": .int(index + 1),
            "buildStepIndex": .int(step),
            "buildStepCount": .int(slide.buildStepCount),
            "pixelWidth": .int(Int(size.width)),
            "pixelHeight": .int(Int(size.height)),
            "theme": context.themeJSON,
            "warnings": .array((analysis[index]?.warnings ?? []).map { .string($0) }),
            "sourceRevision": .string(document.revision),
        ])
        return withImage(output, file: file, arguments)
    }

    private func export(_ arguments: JSON) throws -> ToolOutput {
        let document = try document(arguments)
        try document.check(expectedRevision: arguments["expectedSourceRevision"]?.stringValue)
        let format = arguments["format"]!.stringValue!
        let pixelWidth = arguments["pixelWidth"]?.intValue
        if format == "png", pixelWidth == nil {
            throw ToolError("INVALID_ARGUMENTS", "PNG export needs pixelWidth")
        }
        if format == "pdf", pixelWidth != nil {
            throw ToolError("INVALID_ARGUMENTS", "PDF export is vector: pixelWidth does not apply")
        }
        guard !document.deck.slides.isEmpty else { throw ToolError("EMPTY_DOCUMENT", "the deck has no slides") }
        let slides = try arguments["slideNumber"].map { [try document.slideIndex($0.intValue!)] }
            ?? Array(document.deck.slides.indices)
        let allBuilds = arguments["builds"]?.stringValue == "all"
        let frames = SlideExporter.frames(of: document.deck, slides: slides, allBuilds: allBuilds)
        guard frames.count <= 1000 else {
            throw ToolError("TOO_MANY_FRAMES", "\(frames.count) frames: export at most 1000 at a time")
        }
        let context = try context(for: document)
        let destination = try SlideExporter.outputURL(arguments["outputPath"]!.stringValue!,
                                                      workingDirectory: configuration.workingDirectory)
        let overwrite = arguments["overwrite"]?.boolValue ?? false
        let analysis = DeckInspector.analyse(context, slides: slides)
        var artifacts: [JSON] = []
        var pageSize: JSON = .null

        if format == "png" {
            let names = frames.map { SlideExporter.fileName(slide: $0.slide, step: allBuilds ? $0.step : nil) }
            var size = CGSize.zero
            try SlideExporter.publish(destination, overwrite: overwrite, directory: true) { temporary in
                size = try SlideExporter.renderPNGs(context, frames: frames, pixelWidth: pixelWidth!,
                                                    names: names, into: temporary).size
            }
            artifacts = zip(frames, names).map { frame, name in
                ["path": .string(destination.appendingPathComponent(name).path),
                 "slideNumber": .int(frame.slide + 1), "buildStepIndex": .int(frame.step)]
            }
            pageSize = ["pixelWidth": .int(Int(size.width)), "pixelHeight": .int(Int(size.height))]
        } else {
            try SlideExporter.publish(destination, overwrite: overwrite, directory: false) { temporary in
                _ = try SlideExporter.renderPDF(context, frames: frames, to: temporary)
            }
            artifacts = [["path": .string(destination.path), "pageCount": .int(frames.count)]]
            let size = document.deck.options.aspectRatio.size
            pageSize = ["width": .number(Double(size.width)), "height": .number(Double(size.height)), "unit": "pt"]
        }
        let warnings = DeckInspector.documentWarnings(context)
            + slides.flatMap { index in (analysis[index]?.warnings ?? []).map { "slide \(index + 1): \($0)" } }
        return ToolOutput(structured: [
            "format": .string(format),
            "outputPath": .string(destination.path),
            "frameCount": .int(frames.count),
            "size": pageSize,
            "artifacts": .array(artifacts),
            "theme": context.themeJSON,
            "warnings": .array(warnings.map { .string($0) }),
            "sourceRevision": .string(document.revision),
        ])
    }

    // MARK: - Themes

    func summary(_ entry: ThemeLibrary.Entry) -> JSON {
        .compact([
            "themeID": .string(entry.id),
            "name": .string(entry.name),
            "builtIn": .bool(entry.builtIn),
            "path": entry.url.map { .string($0.path) },
            "revision": .string(entry.revision),
            "variants": .array(entry.document.variants.enumerated().map { index, variant in
                .compact([
                    "variantID": .string(String(index + 1)),
                    "name": .string(variant.name),
                    "backgroundColor": .string(variant.backgroundColor.hexString),
                    "textColor": variant.roleColors["paragraph"].map { .string($0.hexString) },
                    "headerColor": variant.roleColors["header1"].map { .string($0.hexString) },
                    "swatchColor": variant.swatchColor.map { .string($0.hexString) },
                ])
            }),
        ])
    }

    private func resolvedStyles(_ entry: ThemeLibrary.Entry, variantIndex: Int) -> JSON {
        let resolver = StylesheetResolver(theme: entry.document, variantIndex: variantIndex)
        func style(_ s: ResolvedStyle) -> JSON {
            [
                "font": .string(s.fontName),
                "size": .number(Double(s.size)),
                "weight": .string(s.weight.rawValue),
                "italic": .bool(s.italic),
                "color": .string(s.color.hexString),
                "alignment": .string(s.alignment.rawValue),
                "lineHeight": .number(Double(s.lineHeightMultiple)),
                "letterCase": .string(s.letterCase.rawValue),
            ]
        }
        func sheet(_ attributes: SlideAttributes) -> JSON {
            let sheet = resolver.stylesheet(for: attributes)
            let roles: [StyleRole] = [.paragraph] + StyleRole.allHeaderLevels
                + [.strong, .emphasis, .link, .listItem, .code, .blockQuote, .quoteAuthor, .footer,
                   .slideNumber, .footnote, .tableHeader, .tableCell, .presenterNotes]
            let insets = sheet.contentInsets
            return [
                "backgroundColor": .string(sheet.backgroundColor.hexString),
                "styles": .object(roles.map { ($0.key, style(sheet.style($0))) }),
                "contentInsets": ["top": .number(Double(insets.top)), "left": .number(Double(insets.left)),
                                  "bottom": .number(Double(insets.bottom)), "right": .number(Double(insets.right))],
                "codeColors": .array(sheet.codeColors.map { .string($0.hexString) }),
                "unorderedListBullet": .string(sheet.unorderedListBullet),
            ]
        }
        return [
            "regular": sheet(SlideAttributes()),
            "headerOnly": sheet(SlideAttributes(onlyHeaders: true)),
        ]
    }

    private func themeTools() -> [MCPTool] {
        let themeID = Schema.string("Theme ID from list_themes.", minLength: 1, maxLength: 256)
        let variantID = Schema.string("Variant ID: the 1-based number from list_themes, or the variant name.",
                                      minLength: 1, maxLength: 256)
        let expected = Schema.string("Reject the call when the theme's revision differs (from inspect_theme).",
                                     pattern: "^[a-f0-9]{64}$")
        let name = Schema.string("The theme's new name.", minLength: 1, maxLength: 128)
        let color = Schema.color("Opaque colour as #RRGGBB.")
        let alignment = Schema.string("Text alignment.", enum: ["left", "center", "right"])
        let lineHeight = Schema.number("Line height multiple.", minimum: 0.1, maximum: 10)
        let scale = Schema.number("Scale of the sizes against the theme's own (1 = unchanged).",
                                  minimum: 0.25, maximum: 4)
        let font = Schema.string("Exact PostScript fontID of an installed font, from list_fonts.",
                                 minLength: 1, maxLength: 512)
        let kinds = ThemeLibrary.categories.keys.sorted()
        let styleItem = Schema.object([
            ("kind", Schema.string("The style category.", enum: kinds)),
            ("color", color),
            ("fontID", font),
            ("alignment", alignment),
            ("lineHeight", lineHeight),
            ("textScale", scale),
            ("letterCase", Schema.string("default/reset remove the override.",
                                         enum: ["default", "upper", "title", "noUpper", "lower", "reset"])),
            ("colors", Schema.array(Schema.color("Code colour."), description: "code: the five code colours"
                                    + " (keyword, comment, string, number, plain).", minItems: 5, maxItems: 5)),
            ("authorColor", color), ("authorFontID", font), ("authorAlignment", alignment),
            ("authorLineHeight", lineHeight), ("authorTextScale", scale),
            ("bulletCharacter", Schema.string("list: the bullet; empty hides it.", maxLength: 32)),
            ("bulletIndent", Schema.number("list: indent of bulleted items.", minimum: 0, maximum: 1000)),
            ("orderedBulletIndent", Schema.number("list: indent of numbered items.", minimum: 0, maximum: 1000)),
            ("separatorColor", color),
            ("margin", Schema.number("table: cell margin.", minimum: 0, maximum: 1000)),
            ("separatorHeight", Schema.number("table: separator thickness.", minimum: 0, maximum: 1000)),
        ], required: ["kind"], description: "One style category to change. Which fields a kind takes is listed by"
                                             + " inspect_theme (customizableStyles).")

        return [
            MCPTool(
                name: "list_themes",
                title: "List themes",
                description: "List the bundled themes (immutable) and the user theme library, with their variant"
                    + " palettes. catalogRevision identifies the whole ordered catalogue: restart from offset 0"
                    + " if it changes while paging.",
                inputSchema: Schema.object([
                    ("offset", Schema.integer("Start index (default 0).", minimum: 0)),
                    ("limit", Schema.integer("Themes per page (default 50).", minimum: 1, maximum: 50)),
                ]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let (entries, problems) = library.libraryEntries()
                    let all = library.builtIns + entries
                    let offset = arguments["offset"]?.intValue ?? 0
                    let limit = arguments["limit"]?.intValue ?? 50
                    let pageEntries = all.dropFirst(offset).prefix(limit)
                    let catalogRevision = MCPContext.digest(all.map { "\($0.id):\($0.revision)" }.joined(separator: "\n"))
                    return ToolOutput(structured: .compact([
                        "libraryDirectory": .string(library.directory.path),
                        "catalogRevision": .string(catalogRevision),
                        "total": .int(all.count),
                        "themes": .array(pageEntries.map(summary)),
                        "nextOffset": offset + limit < all.count ? .int(offset + limit) : nil,
                        "problems": problems.isEmpty ? nil : .array(problems.map { .string($0) }),
                    ]))
                }),
            MCPTool(
                name: "inspect_theme",
                title: "Inspect theme",
                description: "Inspect one theme and variant: revision, variants, the styles it resolves to for a"
                    + " regular and a header-only 16:9 slide (fonts, sizes, colours, alignment, line height,"
                    + " letter case, insets, code colours), the scales applied by customize_theme, the categories"
                    + " customize_theme accepts with their fields, the available highlight.js themes, and the"
                    + " theme JSON.",
                inputSchema: Schema.object([("themeID", themeID), ("variantID", variantID)], required: ["themeID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let entry = try library.entry(id: arguments["themeID"]!.stringValue!)
                    let variant = try ThemeLibrary.variantIndex(arguments["variantID"]?.stringValue, in: entry.document)
                    var out = summary(entry)
                    out.set("variantID", .string(String(variant + 1)))
                    out.set("resolvedStyles", resolvedStyles(entry, variantIndex: variant))
                    let scales = (try? JSON.parse(ThemeLoader.sanitizeJSON(entry.source)))?["deckperfect-scales"]
                    out.set("scales", scales ?? [:])
                    out.set("customizableStyles", .object(ThemeLibrary.categories.keys.sorted().map { kind in
                        (kind, .array(ThemeLibrary.categories[kind]!.fields.sorted().map { .string($0) }))
                    }))
                    out.set("highlightThemes", .array(HighlightTheme.availableNames.map { .string($0) }))
                    out.set("json", .string(entry.source))
                    return ToolOutput(structured: out)
                }),
            MCPTool(
                name: "apply_theme",
                title: "Apply theme",
                description: "Apply a theme and variant to an open document for every later render, export and"
                    + " presentation in this session. The Markdown file is not changed; a theme: directive in the"
                    + " Markdown still wins (overriddenByDirective says so).",
                inputSchema: Schema.object([("documentID", Schema.documentID), ("themeID", themeID),
                                            ("variantID", variantID), ("expectedRevision", expected)],
                                           required: ["documentID", "themeID"]),
                readOnly: false, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    let entry = try library.entry(id: arguments["themeID"]!.stringValue!)
                    if let expected = arguments["expectedRevision"]?.stringValue, expected != entry.revision {
                        throw ToolError("REVISION_MISMATCH", "the theme changed since it was inspected")
                    }
                    let variant = try ThemeLibrary.variantIndex(arguments["variantID"]?.stringValue, in: entry.document)
                    document.appliedTheme = (entry.id, variant)
                    var state = try state(of: document)
                    state.set("overriddenByDirective", .bool(document.deck.options.themeName != nil))
                    return ToolOutput(structured: state)
                }),
            MCPTool(
                name: "create_theme",
                title: "Create theme",
                description: "Clone a theme into the user library under a new name and a fresh themeID. With a"
                    + " variantID the copy keeps that variant only. Bundled themes stay unchanged; the copy is"
                    + " not applied automatically.",
                inputSchema: Schema.object([("themeID", themeID), ("variantID", variantID), ("name", name),
                                            ("expectedRevision", expected)], required: ["themeID", "name"]),
                readOnly: false,
                handler: { [unowned self] arguments in
                    let entry = try library.create(from: arguments["themeID"]!.stringValue!,
                                                   variant: arguments["variantID"]?.stringValue,
                                                   name: arguments["name"]!.stringValue!,
                                                   expectedRevision: arguments["expectedRevision"]?.stringValue)
                    return ToolOutput(structured: ["theme": summary(entry)])
                }),
            MCPTool(
                name: "import_pptx_theme",
                title: "Import PowerPoint theme",
                description: "Build a library theme from a PowerPoint presentation or template (.pptx, .potx):"
                    + " its colour scheme, heading and body fonts, the title and body sizes, bold, alignment and"
                    + " capitals of the slide master, its background (colour, gradient or picture) and the margins"
                    + " of its placeholders. Three variants: the master's palette, its dark (or light) counterpart,"
                    + " and one on the first accent. Saved as one .dstheme package with the background picture and"
                    + " the installed non-macOS fonts it uses. Pictures and logos of the master are not carried over:"
                    + " the warnings say what was left out. Relative paths use workingDirectory, otherwise the server's.",
                inputSchema: Schema.object([
                    ("path", Schema.string("Path of the .pptx or .potx file.", minLength: 1)),
                    ("name", Schema.string("Name of the new theme (default: the file name).", minLength: 1)),
                    ("workingDirectory", Schema.string("Optional absolute directory for resolving a relative path.")),
                ], required: ["path"]),
                readOnly: false,
                handler: { [unowned self] arguments in
                    var base = configuration.workingDirectory
                    if let directory = arguments["workingDirectory"]?.stringValue {
                        guard directory.hasPrefix("/") || directory.hasPrefix("~") else {
                            throw ToolError("INVALID_ARGUMENTS", "workingDirectory must be absolute")
                        }
                        base = URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)
                    }
                    let raw = (arguments["path"]!.stringValue! as NSString).expandingTildeInPath
                    let url = raw.hasPrefix("/") ? URL(fileURLWithPath: raw)
                        : base.appendingPathComponent(raw).standardizedFileURL
                    let (entry, result) = try library.importPowerPoint(at: url, name: arguments["name"]?.stringValue)
                    return ToolOutput(structured: [
                        "theme": summary(entry),
                        "found": .array(result.summary.map { .string($0) }),
                        "warnings": .array(result.warnings.map { .string($0) }),
                    ])
                }),
            MCPTool(
                name: "customize_theme",
                title: "Customize theme",
                description: "Customize a library theme: background, text (bold and italic included) and header colours, overall text and"
                    + " header scales (idempotent: 1.2 twice stays 1.2), and per-category styles — colour, exact"
                    + " installed fontID, alignment, line height, text scale, letter case, code colours, list"
                    + " bullets and indents, table separators. Colours apply to the chosen variant. Bundled"
                    + " themes are immutable: clone them with create_theme. No rendering.",
                inputSchema: Schema.object([
                    ("themeID", themeID), ("variantID", variantID), ("expectedRevision", expected),
                    ("changes", Schema.object([
                        ("backgroundColor", color), ("textColor", color), ("headerColor", color),
                        ("textScale", scale), ("headerScale", scale),
                        ("styles", Schema.array(styleItem, description: "Per-category changes.",
                                                minItems: 1, maxItems: 18)),
                    ])),
                ], required: ["themeID", "changes"]),
                readOnly: false, idempotent: true,
                handler: { [unowned self] arguments in
                    guard let changes = arguments["changes"], !(changes.objectValue ?? []).isEmpty else {
                        throw ToolError("INVALID_ARGUMENTS", "changes is empty")
                    }
                    let entry = try library.customize(id: arguments["themeID"]!.stringValue!,
                                                      variant: arguments["variantID"]?.stringValue,
                                                      changes: changes,
                                                      expectedRevision: arguments["expectedRevision"]?.stringValue)
                    return ToolOutput(structured: ["theme": summary(entry)])
                }),
            MCPTool(
                name: "rename_theme",
                title: "Rename theme",
                description: "Rename a library theme without changing its themeID or applying it. Bundled themes"
                    + " are immutable.",
                inputSchema: Schema.object([("themeID", themeID), ("name", name), ("expectedRevision", expected)],
                                           required: ["themeID", "name"]),
                readOnly: false, idempotent: true,
                handler: { [unowned self] arguments in
                    let entry = try library.rename(id: arguments["themeID"]!.stringValue!,
                                                   name: arguments["name"]!.stringValue!,
                                                   expectedRevision: arguments["expectedRevision"]?.stringValue)
                    return ToolOutput(structured: ["theme": summary(entry)])
                }),
            MCPTool(
                name: "remove_theme",
                title: "Remove theme",
                description: "Delete a theme from the user library. Refuses bundled themes and themes used by an"
                    + " open document (applied, or named by its theme: directive); decks that are not open"
                    + " cannot be checked.",
                inputSchema: Schema.object([("themeID", themeID), ("expectedRevision", expected)],
                                           required: ["themeID"]),
                readOnly: false, destructive: true,
                handler: { [unowned self] arguments in
                    let entry = try library.entry(id: arguments["themeID"]!.stringValue!)
                    for document in store.all {
                        _ = try? document.refresh()
                        let directive = document.deck.options.themeName.flatMap { library.resolve(directive: $0) }
                        if document.appliedTheme?.id.lowercased() == entry.id.lowercased()
                            || (directive?.id == entry.id && !entry.builtIn) {
                            throw ToolError("THEME_IN_USE", "«\(entry.name)» is used by the open document"
                                            + " \(document.url.lastPathComponent)")
                        }
                    }
                    let removed = try library.remove(id: entry.id,
                                                     expectedRevision: arguments["expectedRevision"]?.stringValue)
                    return ToolOutput(structured: ["removed": true, "themeID": .string(removed.id),
                                                   "name": .string(removed.name)])
                }),
        ]
    }

    // MARK: - Fonts

    private func fontTools() -> [MCPTool] {
        [
            MCPTool(
                name: "list_fonts",
                title: "List fonts",
                description: "List the installed font faces, sorted by fontID (the exact PostScript name). Search"
                    + " family, style or fontID; optionally only monospaced (true) or proportional (false) faces."
                    + " weight is CoreText's normalised weight (-1…1), not a CSS weight.",
                inputSchema: Schema.object([
                    ("query", Schema.string("Substring of family, style or fontID.", maxLength: 256)),
                    ("monospaced", Schema.boolean("Only monospaced (true) or only proportional (false) faces.")),
                    ("offset", Schema.integer("Start index (default 0).", minimum: 0)),
                    ("limit", Schema.integer("Faces per page (default 50).", minimum: 1, maximum: 50)),
                ]),
                readOnly: true, idempotent: true,
                handler: { arguments in
                    let faces = FontCatalogue.search(arguments["query"]?.stringValue,
                                                     monospaced: arguments["monospaced"]?.boolValue)
                    let offset = arguments["offset"]?.intValue ?? 0
                    let limit = arguments["limit"]?.intValue ?? 50
                    return ToolOutput(structured: .compact([
                        "total": .int(faces.count),
                        "fonts": .array(faces.dropFirst(offset).prefix(limit).map(\.json)),
                        "nextOffset": offset + limit < faces.count ? .int(offset + limit) : nil,
                    ]))
                }),
            MCPTool(
                name: "inspect_font",
                title: "Inspect font",
                description: "Inspect an exact PostScript fontID: availability, family, style, weight and"
                    + " bold/italic/monospaced traits. A missing font returns available=false, with no"
                    + " substitution.",
                inputSchema: Schema.object([("fontID", Schema.string("Exact PostScript name.", minLength: 1,
                                                                     maxLength: 512))], required: ["fontID"]),
                readOnly: true, idempotent: true,
                handler: { arguments in
                    let id = arguments["fontID"]!.stringValue!
                    guard let face = FontCatalogue.face(postScriptName: id) else {
                        return ToolOutput(structured: ["fontID": .string(id), "available": false])
                    }
                    var out = face.json
                    out.set("available", true)
                    return ToolOutput(structured: out)
                }),
            MCPTool(
                name: "list_font_substitutes",
                title: "List font substitutes",
                description: "List deckperfect's catalogue of free substitutes for the font families themes ask"
                    + " for, with the state on this machine: installed, a system fallback, or absent (what"
                    + " `deckperfect --fonts` prints). Scripts/fetch-open-fonts.sh installs the missing ones.",
                inputSchema: Schema.object([]),
                readOnly: true, idempotent: true,
                handler: { _ in
                    let resolver = FontResolver.shared
                    let entries: [JSON] = OpenFontCatalog.entries.map { entry in
                        let installed = resolver.isInstalled(entry.openFamily)
                        let fallback = installed ? nil
                            : entry.systemFallbacks.first(where: { resolver.isInstalled($0) })
                        return .compact([
                            "family": .string(entry.family),
                            "substitute": .string(entry.openFamily),
                            "origin": .string(entry.origin.label),
                            "license": .string(entry.license),
                            "state": .string(installed ? "installed" : fallback != nil ? "fallback" : "absent"),
                            "fallback": fallback.map { .string($0) },
                        ])
                    }
                    return ToolOutput(structured: ["entries": .array(entries)])
                }),
        ]
    }

    // MARK: - Documentation

    private func documentationTools() -> [MCPTool] {
        [
            MCPTool(
                name: "search_documentation",
                title: "Search documentation",
                description: "Search deckperfect's documentation — the README (installation, usage, projector"
                    + " mode, engines, fonts, MCP server) and the authoring guide (Markdown syntax, images, code,"
                    + " formulas, diagrams, columns, directives, presenting) — by section.",
                inputSchema: Schema.object([
                    ("query", Schema.string("Words to look for.", minLength: 1)),
                    ("limit", Schema.integer("Results (default 10).", minimum: 1, maximum: 50)),
                ], required: ["query"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let hits = documentation.search(arguments["query"]!.stringValue!,
                                                    limit: arguments["limit"]?.intValue ?? 10)
                    return ToolOutput(structured: ["results": .array(hits.map { hit in
                        [
                            "topicID": .string(hit.topic.id),
                            "title": .string(hit.topic.title),
                            "file": .string(hit.topic.file),
                            "summary": .string(hit.topic.summary),
                            "snippet": .string(hit.snippet),
                            "resourceURI": .string(hit.topic.uri),
                        ]
                    })])
                }),
            MCPTool(
                name: "read_documentation",
                title: "Read documentation",
                description: "Read a topic returned by search_documentation, or \"index\" for the list of every"
                    + " topic (also available as deckperfect://docs/ resources).",
                inputSchema: Schema.object([("topicID", Schema.string("Topic ID or deckperfect://docs/ URI.",
                                                                      minLength: 1))], required: ["topicID"]),
                readOnly: true, idempotent: true,
                handler: { [unowned self] arguments in
                    let id = arguments["topicID"]!.stringValue!
                    if id == "index" || id == "deckperfect://docs/index" {
                        return ToolOutput(structured: ["topicID": "index", "title": "Documentation index",
                                                       "markdown": .string(documentation.indexMarkdown)])
                    }
                    guard let topic = documentation.topic(id) else {
                        throw ToolError("TOPIC_NOT_FOUND", "no topic «\(id)» — search_documentation lists them")
                    }
                    return ToolOutput(structured: [
                        "topicID": .string(topic.id), "title": .string(topic.title),
                        "file": .string(topic.file), "resourceURI": .string(topic.uri),
                        "markdown": .string(topic.markdown),
                    ])
                }),
        ]
    }

    // MARK: - Presentation

    private func presentationTools() -> [MCPTool] {
        [
            MCPTool(
                name: "start_presentation",
                title: "Start presentation",
                description: "Present an open document full screen with deckperfect's projector mode (and the"
                    + " presenter window on a second display), starting from the document's current position."
                    + " Only one presentation runs at a time. Only mode \"fullscreen\" is supported. Displays are"
                    + " numbered from 1, as in `deckperfect --present`.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("mode", Schema.string("fullscreen (default); windowed and rehearsal are not supported.",
                                           enum: ["fullscreen", "windowed", "rehearsal"])),
                    ("projectorDisplay", Schema.integer("Display for the projection, from 1.", minimum: 1)),
                    ("notesDisplay", Schema.integer("Display for the presenter window, from 1.", minimum: 1)),
                ], required: ["documentID"]),
                readOnly: false,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    let mode = arguments["mode"]?.stringValue ?? "fullscreen"
                    guard mode == "fullscreen" else {
                        throw ToolError("UNSUPPORTED_MODE", "deckperfect presents full screen only; \(mode) is not"
                                        + " available")
                    }
                    _ = try presenter.start(document: document, context: try context(for: document),
                                            projectorDisplay: arguments["projectorDisplay"]?.intValue,
                                            notesDisplay: arguments["notesDisplay"]?.intValue)
                    return ToolOutput(structured: try state(of: document))
                }),
            MCPTool(
                name: "stop_presentation",
                title: "Stop presentation",
                description: "Stop presenting a document; already stopped is success. The position the"
                    + " presentation reached becomes the document's current position.",
                inputSchema: Schema.object([("documentID", Schema.documentID)], required: ["documentID"]),
                readOnly: false, idempotent: true,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    if let position = presenter.session(for: document.id)?.position?.position {
                        document.preview = position
                    }
                    let wasRunning = presenter.stop(documentID: document.id)
                    var state = try state(of: document)
                    state.set("wasRunning", .bool(wasRunning))
                    return ToolOutput(structured: state)
                }),
            MCPTool(
                name: "navigate_presentation",
                title: "Navigate presentation",
                description: "Navigate the running presentation of a document, or its current position when it"
                    + " is not running. next/previous include build steps; next_slide, previous_slide, first and"
                    + " last move by slide; go_to_slide needs slideNumber.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("action", Schema.string("The move.", enum: ["next", "previous", "next_slide", "previous_slide",
                                                                 "go_to_slide", "first", "last"])),
                    ("slideNumber", Schema.integer("For go_to_slide: 1-based slide number.", minimum: 1)),
                ], required: ["documentID", "action"]),
                readOnly: false,
                handler: { [unowned self] arguments in
                    let document = try document(arguments)
                    guard !document.deck.slides.isEmpty else {
                        throw ToolError("EMPTY_DOCUMENT", "the deck has no slides")
                    }
                    let navigation: PresentationNavigation
                    let command: String
                    switch arguments["action"]!.stringValue! {
                    case "next": navigation = .next; command = "next"
                    case "previous": navigation = .previous; command = "previous"
                    case "next_slide": navigation = .nextSlide; command = "next_slide"
                    case "previous_slide": navigation = .previousSlide; command = "previous_slide"
                    case "first": navigation = .first; command = "first"
                    case "last": navigation = .last; command = "last"
                    default:
                        guard let number = arguments["slideNumber"]?.intValue else {
                            throw ToolError("INVALID_ARGUMENTS", "go_to_slide needs slideNumber")
                        }
                        let index = try document.slideIndex(number)
                        navigation = .goTo(slide: index, step: 0)
                        command = "goto \(index) 0"
                    }
                    if let session = presenter.session(for: document.id) {
                        document.preview = try session.send(command).position
                    } else {
                        document.preview = navigation.apply(to: document.preview, in: document.deck)
                    }
                    return ToolOutput(structured: try state(of: document))
                }),
        ]
    }
}
