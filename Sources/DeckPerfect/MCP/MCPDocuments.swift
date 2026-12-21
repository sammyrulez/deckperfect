import Foundation
import CryptoKit

/// A deck opened through `open_document`, held by the server process.
///
/// The Markdown on disk is the truth: before every use the document compares
/// the modification date and size of the file, and re-reads and re-parses it
/// when they changed. There is no editor, so there are no unsaved changes.
final class OpenDocument {
    let id: UUID
    let url: URL
    private(set) var source = ""
    private(set) var revision = ""
    private(set) var deck: SlideDeck
    private var stamp: (date: Date?, size: Int)?

    /// The theme chosen with `apply_theme`: used when the Markdown names none.
    var appliedTheme: (id: String, variantIndex: Int)?
    /// Where a stopped presentation stands: `navigate_presentation` moves it,
    /// `start_presentation` starts from it.
    var preview = PresentationPosition(slide: 0, step: 0)

    init(url: URL) throws {
        self.id = UUID()
        self.url = url
        self.deck = SlideDeck(slides: [], options: DeckOptions(), baseURL: url.deletingLastPathComponent())
        try reload()
    }

    /// Re-reads the file when it changed on disk. Returns whether it did.
    @discardableResult
    func refresh() throws -> Bool {
        guard OpenDocument.stamp(of: url).map({ $0.date != stamp?.date || $0.size != stamp?.size }) ?? true
        else { return false }
        let before = revision
        try reload()
        return revision != before
    }

    func reload() throws {
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw ToolError("DOCUMENT_UNREADABLE", "cannot read \(url.path) — was it moved or deleted?")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ToolError("DOCUMENT_UNREADABLE", "\(url.path) is not UTF-8 text")
        }
        stamp = OpenDocument.stamp(of: url)
        source = text
        revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        deck = DeckParser().parse(text, baseURL: url.deletingLastPathComponent())
        clampPreview()
    }

    private func clampPreview() {
        guard !deck.slides.isEmpty else { preview = PresentationPosition(slide: 0, step: 0); return }
        let slide = min(preview.slide, deck.slides.count - 1)
        let step = min(preview.step, deck.slides[slide].buildStepCount - 1)
        preview = PresentationPosition(slide: slide, step: step)
    }

    private static func stamp(of url: URL) -> (date: Date?, size: Int)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.modificationDate] as? Date, (attributes[.size] as? NSNumber)?.intValue ?? 0)
    }

    /// Rejects a call made against an older reading of the file.
    func check(expectedRevision: String?) throws {
        if let expectedRevision, expectedRevision != revision {
            throw ToolError("REVISION_MISMATCH", "the document changed (revision \(revision));"
                            + " read it again")
        }
    }

    /// The 0-based index of a 1-based slide number, or an error naming the range.
    func slideIndex(_ number: Int) throws -> Int {
        guard number >= 1, number <= deck.slides.count else {
            throw ToolError("SLIDE_NOT_FOUND", deck.slides.isEmpty
                            ? "the document has no slides"
                            : "slide \(number) does not exist: the document has \(deck.slides.count)")
        }
        return number - 1
    }
}

/// The open documents, by ID.
final class DocumentStore {
    private var documents: [UUID: OpenDocument] = [:]
    private var order: [UUID] = []

    var all: [OpenDocument] { order.compactMap { documents[$0] } }

    /// Opens a deck, or returns the one already open for the same file: the
    /// same path twice is one document, as an editor would do.
    func open(path: String, workingDirectory: URL) throws -> (document: OpenDocument, alreadyOpen: Bool) {
        let expanded = (path as NSString).expandingTildeInPath
        let url = (expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : workingDirectory.appendingPathComponent(expanded)).standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ToolError("FILE_NOT_FOUND", "no file at \(url.path)")
        }
        guard !isDirectory.boolValue else {
            throw ToolError("NOT_A_DOCUMENT", "\(url.path) is a directory: open the Markdown file inside it")
        }
        if let existing = all.first(where: { $0.url == url }) {
            try existing.refresh()
            return (existing, true)
        }
        let document = try OpenDocument(url: url)
        documents[document.id] = document
        order.append(document.id)
        return (document, false)
    }

    /// The document with this ID, freshly re-read if the file changed.
    func document(_ id: String) throws -> OpenDocument {
        guard let uuid = UUID(uuidString: id), let document = documents[uuid] else {
            throw ToolError("DOCUMENT_NOT_FOUND", "no open document with ID \(id) — call open_document first")
        }
        try document.refresh()
        return document
    }

    func close(_ id: UUID) {
        documents[id] = nil
        order.removeAll { $0 == id }
    }
}

/// What it takes to lay out and draw a deck: the parsed deck with its theme,
/// the stylesheet resolver and the image loader. The same preparation as
/// `DeckPerfect.render`, with the theme chosen by the server's rule.
struct DeckContext {
    var deck: SlideDeck
    var theme: ThemeLibrary.Entry
    var variantIndex: Int
    var resolver: StylesheetResolver
    var images: ImageLoader
    /// Where the theme came from: `directive`, `applied`, `argument` or `default`.
    var themeSource: String
    /// Problems with the theme choice itself (an unknown `theme:` name).
    var warnings: [String]

    /// Prepares a deck. For a document the theme comes from the Markdown's
    /// `theme:` directive first — Deckset's rule, "Markdown directives may
    /// override" — then from `apply_theme`, then Plain. The `theme` argument of
    /// `render_markdown` instead wins over the directive (`requestedWins`), as
    /// in Deckset: it is the explicit choice of that one call.
    static func make(deck: SlideDeck, library: ThemeLibrary,
                     requested: (id: String, variantIndex: Int)?, requestedSource: String,
                     requestedWins: Bool = false) throws -> DeckContext {
        var warnings: [String] = []
        var theme: ThemeLibrary.Entry?
        var variant = 0
        var source = "default"

        if requestedWins, let requested {
            theme = try library.entry(id: requested.id)
            variant = requested.variantIndex
            source = requestedSource
        }
        if theme == nil, let name = deck.options.themeName {
            if let found = library.resolve(directive: name) {
                theme = found
                variant = deck.options.themeVariant.map { max($0 - 1, 0) } ?? 0
                source = "directive"
            } else {
                warnings.append("unknown theme «\(name)» in the theme: directive — not a bundled theme"
                                + " nor one of the library")
            }
        }
        if theme == nil, let requested {
            // A library theme applied and then deleted from disk must not make
            // the document unusable: Plain, and a warning that says why.
            if let found = try? library.entry(id: requested.id) {
                theme = found
                variant = requested.variantIndex
                source = requestedSource
            } else {
                warnings.append("the applied theme «\(requested.id)» is no longer in the library — Plain used")
            }
        }
        let chosen = try theme ?? library.entry(id: "plain")
        variant = min(max(variant, 0), max(chosen.document.variants.count - 1, 0))

        FontResolver.shared.reset()
        FontResolver.shared.substitutions = [:]
        FontResolver.shared.usesOpenFontCatalog = true

        return DeckContext(deck: deck, theme: chosen, variantIndex: variant,
                           resolver: StylesheetResolver(theme: chosen.document, variantIndex: variant),
                           images: ImageLoader(baseURL: deck.baseURL),
                           themeSource: source, warnings: warnings)
    }

    var themeJSON: JSON {
        [
            "themeID": .string(theme.id),
            "name": .string(theme.name),
            "variantID": .string(String(variantIndex + 1)),
            "variantName": .string(theme.document.variants.indices.contains(variantIndex)
                                   ? theme.document.variants[variantIndex].name : ""),
            "source": .string(themeSource),
        ]
    }
}
