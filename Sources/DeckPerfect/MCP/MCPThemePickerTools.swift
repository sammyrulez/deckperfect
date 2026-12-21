import Foundation
import CoreGraphics

/// The theme picker over MCP: `preview_themes` shows the user their deck in
/// the available themes as one labelled image, `set_document_theme` writes
/// the one they choose into the Markdown. It is the one tool that edits the
/// source, on purpose: a choice that stayed in the session would be lost.
extension MCPContext {
    func themePickerTools() -> [MCPTool] {
        let themeID = Schema.string("Theme ID from list_themes.", minLength: 1, maxLength: 256)
        return [
            MCPTool(
                name: "preview_themes",
                title: "Preview themes",
                description: "Render the document's own slides in the available themes and variants as one"
                    + " labelled PNG grid, returned inline. With several themes (default: every bundled and"
                    + " library theme) each row is a theme and each cell a variant on the first sample slide;"
                    + " with a single themeID each row is a variant and each cell a sample slide. The sample"
                    + " slides are the first slide, one with body text and one with code or images, unless"
                    + " slideNumbers chooses them. Each label (\"Folio 3\") is exactly what set_document_theme"
                    + " writes. Show the image to the user and let them choose; then call set_document_theme"
                    + " with the documentRevision returned here.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("themeIDs", Schema.array(themeID, description: "Themes to show (default: all).", minItems: 1)),
                    ("slideNumbers", Schema.array(Schema.integer("1-based slide number.", minimum: 1),
                                                  description: "Sample slides (default: chosen automatically).",
                                                  minItems: 1, maxItems: 3)),
                    ("cellPixelWidth", Schema.integer("Width of each preview (default 320).",
                                                      minimum: 64, maximum: 640)),
                    ("offset", Schema.integer("First row, when the previous call returned nextOffset.", minimum: 0)),
                    ("outputPath", Schema.string("Also save the PNG at this path; its parent must exist.",
                                                 minLength: 1)),
                    ("overwrite", Schema.boolean("Replace an existing outputPath (default false).")),
                ], required: ["documentID"]),
                readOnly: false, idempotent: true,
                handler: { [unowned self] arguments in try previewThemes(arguments) }),
            MCPTool(
                name: "set_document_theme",
                title: "Set document theme",
                description: "Write theme: Name, n into the document's Markdown file, replacing the theme"
                    + " directive in effect (plain command or YAML frontmatter) and removing any that would"
                    + " contradict it; nothing else in the file changes. Pass the documentRevision from"
                    + " preview_themes as expectedDocumentRevision so a file edited meanwhile is not"
                    + " overwritten. A theme applied with apply_theme for this document is cleared.",
                inputSchema: Schema.object([
                    ("documentID", Schema.documentID),
                    ("themeID", themeID),
                    ("variantID", Schema.string("Variant ID: the 1-based number, or the variant name.",
                                                minLength: 1, maxLength: 256)),
                    ("expectedDocumentRevision", Schema.string("Reject the call when the source changed.",
                                                               minLength: 1)),
                ], required: ["documentID", "themeID", "variantID"]),
                readOnly: false, destructive: false, idempotent: true,
                handler: { [unowned self] arguments in try setDocumentTheme(arguments) }),
        ]
    }

    private func choice(_ entry: ThemeLibrary.Entry) -> ThemeChoice {
        ThemeChoice(id: entry.id, directiveName: library.directiveName(for: entry), document: entry.document)
    }

    private func previewThemes(_ arguments: JSON) throws -> ToolOutput {
        let document = try document(arguments)
        let context = try context(for: document)
        let deck = document.deck
        guard !deck.slides.isEmpty else { throw ToolError("SLIDE_NOT_FOUND", "the document has no slides") }

        let samples = try arguments["slideNumbers"]?.arrayValue.map { numbers in
            try numbers.map { try document.slideIndex($0.intValue ?? 0) }
        } ?? ThemeSampleSlides.pick(deck)
        let entries = try arguments["themeIDs"]?.arrayValue.map { ids in
            try ids.map { try library.entry(id: $0.stringValue ?? "") }
        } ?? library.allEntries()
        let themes = entries.map(choice)
        let closeUp = themes.count == 1

        let width = arguments["cellPixelWidth"]?.intValue ?? 320
        let renderer = ThemePreviewRenderer(deck: deck, images: ImageLoader(baseURL: deck.baseURL))
        let cellSize = CGSize(width: width, height: Int((CGFloat(width) * renderer.aspect).rounded()))

        // A row is a theme (overview) or a variant (close-up); each row is a
        // list of (theme, variant index, slide index).
        typealias Spot = (theme: ThemeChoice, variant: Int, slide: Int)
        let allRows: [[Spot]] = closeUp
            ? themes[0].document.variants.indices.map { variant in samples.map { (themes[0], variant, $0) } }
            : themes.map { theme in theme.document.variants.indices.map { (theme, $0, samples[0]) } }

        let offset = arguments["offset"]?.intValue ?? 0
        guard offset < allRows.count else {
            throw ToolError("INVALID_ARGUMENTS", "offset \(offset) is past the last row (\(allRows.count))")
        }
        let perPage = ThemeContactSheet.rowsPerPage(cellSize: cellSize)
        let rows = Array(allRows[offset..<min(offset + perPage, allRows.count)])
        let next = offset + perPage < allRows.count ? offset + perPage : nil

        let current = (context.theme.id, context.variantIndex)
        var cells: [JSON] = []
        let sheetRows: [[ContactCell]] = rows.enumerated().map { row, spots in
            spots.enumerated().map { column, spot in
                let image = renderer.image(spot.theme, variantIndex: spot.variant, slideIndex: spot.slide,
                                           pixelWidth: width)
                var label = spot.theme.label(variant: spot.variant + 1)
                if closeUp { label += " · slide \(spot.slide + 1)" }
                cells.append(.compact([
                    "label": .string(spot.theme.label(variant: spot.variant + 1)),
                    "themeID": .string(spot.theme.id),
                    "variantID": .string(String(spot.variant + 1)),
                    "slideNumber": .int(spot.slide + 1),
                    "row": .int(offset + row),
                    "column": .int(column),
                ]))
                return ContactCell(image: image, label: label,
                                   highlighted: spot.theme.id == current.0 && spot.variant == current.1)
            }
        }
        // Warnings are known once every cell of a combination is rendered.
        cells = cells.map { cell in
            var cell = cell
            let theme = themes.first { $0.id == cell["themeID"]?.stringValue }!
            let notes = renderer.warnings(theme, variantIndex: (cell["variantID"]?.stringValue).flatMap(Int.init)! - 1)
            if !notes.isEmpty { cell.set("warnings", .array(notes.map { .string($0) })) }
            return cell
        }

        guard let sheet = ThemeContactSheet.image(rows: sheetRows, cellSize: cellSize),
              let png = ThemeContactSheet.png(sheet) else {
            throw ToolError("RENDER_FAILED", "the preview sheet could not be drawn")
        }
        var savedPath: String?
        if let path = arguments["outputPath"]?.stringValue {
            let destination = try SlideExporter.outputURL(path, workingDirectory: configuration.workingDirectory)
            try SlideExporter.publish(destination, overwrite: arguments["overwrite"]?.boolValue ?? false,
                                      directory: false) { temporary in try png.write(to: temporary) }
            savedPath = destination.path
        }

        let structured: JSON = .compact([
            "documentRevision": .string(document.revision),
            "sampleSlides": .array(samples.map { .int($0 + 1) }),
            "currentTheme": context.themeJSON,
            "layout": .string(closeUp ? "close-up" : "overview"),
            "cells": .array(cells),
            "imageSize": ["width": .int(sheet.width), "height": .int(sheet.height)],
            "nextOffset": next.map { .int($0) },
            "outputPath": savedPath.map { .string($0) },
        ])
        let image: JSON = ["type": "image", "data": .string(png.base64EncodedString()), "mimeType": "image/png"]
        return ToolOutput(structured: structured, extraContent: [image])
    }

    private func setDocumentTheme(_ arguments: JSON) throws -> ToolOutput {
        let document = try document(arguments)
        let entry = try library.entry(id: arguments["themeID"]!.stringValue!)
        let variant = try ThemeLibrary.variantIndex(arguments["variantID"]?.stringValue, in: entry.document)
        let name = library.directiveName(for: entry)
        let written: ThemeDirectiveWriter.Result
        let revision: String
        do {
            (written, revision) = try ThemeDirectiveWriter.write(
                to: document.url, name: name, variant: variant + 1,
                expectedRevision: arguments["expectedDocumentRevision"]?.stringValue)
        } catch let failure as ThemeDirectiveWriter.Failure {
            throw ToolError(failure.code, failure.description)
        }
        try document.reload()
        document.appliedTheme = nil

        var warnings: [JSON] = []
        if !entry.builtIn {
            warnings.append(.string("«\(entry.name)» is a library theme: deckperfect without --mcp does not"
                                    + " read the theme library and will render this deck with Plain"))
        }
        return ToolOutput(structured: .compact([
            "documentRevision": .string(revision),
            "line": .string(written.line),
            "location": .string(written.location.rawValue),
            "theme": try context(for: document).themeJSON,
            "warnings": warnings.isEmpty ? nil : .array(warnings),
        ]))
    }
}
