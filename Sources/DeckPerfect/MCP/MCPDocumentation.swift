import Foundation

/// The documentation the server can search and read: README.md, AUTHORING.md
/// and the pages of the user guide (`docs/guide/NN-name.md`), embedded in the
/// binary at build time and cut into topics at their headings. A guide page's
/// topics are named `guide/<name>/…`, without the number.
///
/// A topic is a heading (`#`, `##` or `###`) with its text: up to the next
/// heading of any level for the title of the file, up to the next heading of
/// the same or a higher level otherwise — a `##` section therefore includes its
/// `###` subsections, and each subsection is a topic of its own as well.
/// Headings inside code fences are examples of slides, not sections.
struct DocumentationIndex {
    struct Topic {
        var id: String
        var title: String
        var file: String
        var level: Int
        var markdown: String

        /// The first sentence-like line of the body: the summary in listings.
        var summary: String {
            let lines = markdown.components(separatedBy: "\n").dropFirst()
            let first = lines.first { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.isEmpty && !trimmed.hasPrefix("#") && !trimmed.hasPrefix("```")
                    && !trimmed.hasPrefix("|") && !trimmed.hasPrefix(">")
            }
            let text = first?.trimmingCharacters(in: .whitespaces) ?? title
            return text.count > 160 ? String(text.prefix(157)) + "…" : text
        }

        var uri: String { "deckperfect://docs/\(id)" }
    }

    private(set) var topics: [Topic] = []

    init(files: [(name: String, text: String)]) {
        for file in files {
            let prefix = DocumentationIndex.prefix(forFile: file.name)
            topics += DocumentationIndex.split(file.text, file: file.name, prefix: prefix)
        }
    }

    /// `README.md` → `readme`; `07-mcp.md`, a page of the user guide, →
    /// `guide/mcp`.
    static func prefix(forFile name: String) -> String {
        let base = name.replacingOccurrences(of: ".md", with: "").lowercased()
        let digits = base.prefix { $0.isNumber }
        guard !digits.isEmpty, base.dropFirst(digits.count).first == "-" else { return base }
        return "guide/" + base.dropFirst(digits.count + 1)
    }

    /// The embedded copy of the documentation.
    static let embedded = DocumentationIndex(files: EmbeddedDocumentation.files)

    func topic(_ id: String) -> Topic? {
        let key = id.hasPrefix("deckperfect://docs/") ? String(id.dropFirst("deckperfect://docs/".count)) : id
        return topics.first { $0.id == key }
    }

    // MARK: - Splitting

    static func split(_ text: String, file: String, prefix: String) -> [Topic] {
        let lines = text.components(separatedBy: "\n")
        var headings: [(line: Int, level: Int, title: String)] = []
        var insideFence = false
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { insideFence.toggle(); continue }
            guard !insideFence, line.hasPrefix("#") else { continue }
            let level = line.prefix { $0 == "#" }.count
            guard (1...3).contains(level), line.dropFirst(level).first == " " else { continue }
            headings.append((index, level, line.dropFirst(level).trimmingCharacters(in: .whitespaces)))
        }

        var used: [String: Int] = [:]
        var topics: [Topic] = []
        for (position, heading) in headings.enumerated() {
            let end = headings[(position + 1)...].first { next in
                heading.level == 1 || next.level <= heading.level
            }?.line ?? lines.count
            let body = lines[heading.line..<end].joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var slug = heading.level == 1 ? prefix : prefix + "/" + slugify(heading.title)
            if let count = used[slug] {
                used[slug] = count + 1
                slug += "-\(count + 1)"
            } else {
                used[slug] = 1
            }
            topics.append(Topic(id: slug, title: heading.title, file: file,
                                level: heading.level, markdown: body))
        }
        return topics
    }

    /// `## 4. Code` → `4-code`; `### The three mechanisms that matter` →
    /// `the-three-mechanisms-that-matter`.
    static func slugify(_ title: String) -> String {
        var out = ""
        var pendingDash = false
        for character in title.lowercased() {
            if character.isLetter || character.isNumber {
                if pendingDash, !out.isEmpty { out += "-" }
                pendingDash = false
                out.append(character)
            } else {
                pendingDash = true
            }
        }
        return out.isEmpty ? "section" : out
    }

    // MARK: - Searching

    struct Hit {
        var topic: Topic
        var score: Int
        var snippet: String
    }

    /// Topics where the terms of the query appear: a term in the title weighs
    /// more than one in the text, and every topic that matches at least one term
    /// is listed, the best first.
    func search(_ query: String, limit: Int) -> [Hit] {
        let terms = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 || Int($0) != nil }
        guard !terms.isEmpty else { return [] }

        var hits: [Hit] = []
        for topic in topics {
            let title = topic.title.lowercased()
            let body = topic.markdown.lowercased()
            var score = 0
            var matched = 0
            for term in terms {
                let inTitle = title.contains(term)
                let inBody = min(body.components(separatedBy: term).count - 1, 10)
                if inTitle || inBody > 0 { matched += 1 }
                score += (inTitle ? 10 : 0) + inBody
            }
            guard matched > 0 else { continue }
            // Topics containing every term come before those with only some.
            score += matched == terms.count ? 20 : 0
            // A section and its subsection would tie: the narrower one first.
            score += topic.level
            hits.append(Hit(topic: topic, score: score,
                            snippet: DocumentationIndex.snippet(topic.markdown, terms: terms)))
        }
        return Array(hits.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
            .prefix(limit))
    }

    /// About two hundred characters around the first term found.
    static func snippet(_ text: String, terms: [String]) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let lower = flat.lowercased()
        guard let range = terms.compactMap({ lower.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound })
        else { return String(flat.prefix(200)) }
        let offset = lower.distance(from: lower.startIndex, to: range.lowerBound)
        let start = max(offset - 80, 0)
        let characters = Array(flat)
        let end = min(start + 200, characters.count)
        return (start > 0 ? "…" : "") + String(characters[start..<end])
            + (end < characters.count ? "…" : "")
    }

    // MARK: - Resources

    var resources: [JSON] {
        var out: [JSON] = [[
            "uri": "deckperfect://docs/index",
            "name": "index",
            "title": "Documentation index",
            "description": "Every topic of the README, the authoring guide and the user guide",
            "mimeType": "text/markdown",
        ]]
        for topic in topics {
            out.append([
                "uri": .string(topic.uri),
                "name": .string(topic.id),
                "title": .string(topic.title),
                "description": .string(topic.summary),
                "mimeType": "text/markdown",
            ])
        }
        return out
    }

    var indexMarkdown: String {
        var out = "# deckperfect documentation\n\n"
        for topic in topics {
            out += String(repeating: "  ", count: max(topic.level - 1, 0))
                + "- `\(topic.id)` — \(topic.title)\n"
        }
        return out
    }

    func resource(uri: String) -> JSON? {
        if uri == "deckperfect://docs/index" {
            return ["uri": .string(uri), "mimeType": "text/markdown", "text": .string(indexMarkdown)]
        }
        guard uri.hasPrefix("deckperfect://docs/"), let topic = topic(uri) else { return nil }
        return ["uri": .string(uri), "mimeType": "text/markdown", "text": .string(topic.markdown)]
    }
}
