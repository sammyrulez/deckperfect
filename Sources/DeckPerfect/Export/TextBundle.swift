import Foundation

/// TextBundle: a deck packed with its assets into one directory, to move or
/// share it whole (`text.md`, `info.json`, `assets/`).
///
/// Conversion works on the Markdown source, not on the parsed deck: the text is
/// kept byte for byte, except for the references it rewrites.
///
/// - Inside `plot`/`chart` fences, the `dataFile` values (and the older
///   `"data": "file.csv"`) that point to an existing file are copied to
///   `assets/plot-data/` and rewritten to point there.
/// - Outside fences, local images `![…](path)` are copied to `assets/` and
///   rewritten.
/// - Missing files cannot be copied: their reference stays as it is, and a
///   warning says which chart or image will need them restored.
/// - Remote URLs are left alone.
///
/// The documented limitation applies: datasets of charts written inside a
/// quoted YAML `footer` or `pause-screen` value are not rewritten. Charts in
/// regular slides, multiline `<<<`/`>>>` blocks and YAML literal blocks are
/// plain lines of the source and are handled like any other.
public enum TextBundle {
    public static let datasetDirectory = "assets/plot-data"

    public struct BundleError: Error, CustomStringConvertible {
        public var description: String
        public init(_ description: String) { self.description = description }
    }

    /// The outcome of a conversion, before anything is written.
    public struct Conversion {
        /// The rewritten Markdown.
        public var text: String
        /// Files to copy: the source on disk, and the path inside the bundle.
        public var assets: [(source: URL, path: String)]
        public var warnings: [String]
        public var datasetCount: Int { assets.filter { $0.path.hasPrefix(TextBundle.datasetDirectory + "/") }.count }
        public var imageCount: Int { assets.count - datasetCount }
    }

    // MARK: - Reading

    /// The Markdown file to read for an input: the `text.md` (or
    /// `text.markdown`) inside a `.textbundle`, the input itself otherwise.
    public static func markdownFile(for input: URL) -> URL {
        guard input.pathExtension.lowercased() == "textbundle" else { return input }
        for name in ["text.md", "text.markdown"] {
            let candidate = input.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return input.appendingPathComponent("text.md")
    }

    // MARK: - Converting

    public static func convert(markdown: String, baseURL: URL) -> Conversion {
        var assets: [(source: URL, path: String)] = []
        var warnings: [String] = []
        var targets: [URL: String] = [:]
        var taken: Set<String> = []

        func target(for source: URL, in directory: String) -> String {
            if let existing = targets[source] { return existing }
            let name = source.lastPathComponent
            let base = (name as NSString).deletingPathExtension
            let suffix = (name as NSString).pathExtension
            var candidate = "\(directory)/\(name)"
            var counter = 2
            while taken.contains(candidate.lowercased()) {
                candidate = "\(directory)/\(base)-\(counter)" + (suffix.isEmpty ? "" : ".\(suffix)")
                counter += 1
            }
            taken.insert(candidate.lowercased())
            targets[source] = candidate
            assets.append((source, candidate))
            return candidate
        }

        var lines = markdown.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            if let fence = openingFence(lines[index]) {
                // Find the closing fence; an unclosed one runs to the end.
                var end = index + 1
                while end < lines.count, !isClosing(lines[end], of: fence) { end += 1 }
                if BlockParser.diagramEngine(fence.language) == .plot, end > index + 1 {
                    let body = lines[(index + 1)..<end].joined(separator: "\n")
                    let rewritten = rewriteDatasets(in: body, baseURL: baseURL,
                                                    warnings: &warnings) { source in
                        target(for: source, in: datasetDirectory)
                    }
                    if rewritten != body {
                        let replacement = rewritten.components(separatedBy: "\n")
                        lines.replaceSubrange((index + 1)..<end, with: replacement)
                        end = index + 1 + replacement.count
                    }
                }
                index = end + 1
                continue
            }
            lines[index] = rewriteImages(in: lines[index], baseURL: baseURL,
                                         warnings: &warnings) { source in
                target(for: source, in: "assets")
            }
            index += 1
        }
        return Conversion(text: lines.joined(separator: "\n"), assets: assets, warnings: warnings)
    }

    /// Converts the deck at `input` and writes the bundle at `output`, which must
    /// end in `.textbundle`. An existing bundle there is replaced.
    @discardableResult
    public static func write(markdownAt input: URL, to output: URL) throws -> Conversion {
        guard output.pathExtension.lowercased() == "textbundle" else {
            throw BundleError("the TextBundle must have a .textbundle extension: \(output.path)")
        }
        let file = markdownFile(for: input)
        let markdown = try String(contentsOf: file, encoding: .utf8)
        let conversion = convert(markdown: markdown, baseURL: file.deletingLastPathComponent())

        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: output.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else {
                throw BundleError("\(output.path) exists and is not a TextBundle")
            }
            try manager.removeItem(at: output)
        }
        try manager.createDirectory(at: output, withIntermediateDirectories: true)
        try conversion.text.write(to: output.appendingPathComponent("text.md"),
                                  atomically: true, encoding: .utf8)
        let info: [String: Any] = [
            "version": 2,
            "type": "net.daringfireball.markdown",
            "transient": false,
            "creatorIdentifier": "deckperfect",
        ]
        let json = try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: output.appendingPathComponent("info.json"))
        for asset in conversion.assets {
            let destination = output.appendingPathComponent(asset.path)
            try manager.createDirectory(at: destination.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
            try manager.copyItem(at: asset.source, to: destination)
        }
        return conversion
    }

    // MARK: - Fences

    struct Fence {
        var marker: Character
        var length: Int
        var language: String?
    }

    static func openingFence(_ line: String) -> Fence? {
        let trimmed = line.drop(while: { $0 == " " })
        guard line.count - trimmed.count <= 3, let marker = trimmed.first,
              marker == "`" || marker == "~" else { return nil }
        let length = trimmed.prefix(while: { $0 == marker }).count
        guard length >= 3 else { return nil }
        let info = trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces)
        if marker == "`", info.contains("`") { return nil }
        let language = info.split(whereSeparator: { $0 == "," || $0 == " " }).first.map(String.init)
        return Fence(marker: marker, length: length, language: language)
    }

    static func isClosing(_ line: String, of fence: Fence) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count >= fence.length && trimmed.allSatisfy { $0 == fence.marker }
    }

    // MARK: - Rewriting

    /// Rewrites the string values of `dataFile` and `data` that name an existing
    /// dataset. The JSON is edited as text, so the author's formatting stays.
    static func rewriteDatasets(in body: String, baseURL: URL, warnings: inout [String],
                                target: (URL) -> String) -> String {
        var out = body
        for name in PlotSpec.datasetNames(in: body) {
            guard !name.contains("://") else { continue }
            guard let url = try? PlotSpec.resolve(name, baseURL: baseURL),
                  FileManager.default.fileExists(atPath: url.path) else {
                warnings.append("chart dataset not found, its reference is kept: «\(name)»")
                continue
            }
            let destination = target(url)
            guard let literal = jsonString(name), let replacement = jsonString(destination) else { continue }
            let pattern = #"("(?:dataFile|data)"\s*:\s*)"# + NSRegularExpression.escapedPattern(for: literal)
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            out = regex.stringByReplacingMatches(
                in: out, range: NSRange(out.startIndex..., in: out),
                withTemplate: "$1" + NSRegularExpression.escapedTemplate(for: replacement))
        }
        return out
    }

    /// `![alt](path "title")` with a local path that exists: copied and rewritten.
    static func rewriteImages(in line: String, baseURL: URL, warnings: inout [String],
                              target: (URL) -> String) -> String {
        guard line.contains("!["),
              let regex = try? NSRegularExpression(pattern: #"(!\[[^\]]*\]\()(<[^>]+>|[^)\s]+)"#) else {
            return line
        }
        var out = line
        for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed() {
            guard let range = Range(match.range(at: 2), in: line),
                  let outRange = Range(match.range(at: 2), in: out) else { continue }
            var raw = String(line[range])
            let bracketed = raw.hasPrefix("<")
            if bracketed { raw = String(raw.dropFirst().dropLast()) }
            if raw.contains("://") || raw.hasPrefix("data:") || raw.hasPrefix("#") { continue }
            let path = raw.removingPercentEncoding ?? raw
            let expanded = (path as NSString).expandingTildeInPath
            let url = (expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded)
                : baseURL.appendingPathComponent(expanded)).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                warnings.append("image not found, its reference is kept: «\(raw)»")
                continue
            }
            let destination = target(url)
            let written = destination.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                ?? destination
            out.replaceSubrange(outRange, with: bracketed ? "<\(destination)>" : written)
        }
        return out
    }

    /// The JSON literal of a string, quotes included.
    private static func jsonString(_ value: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
              let array = String(data: data, encoding: .utf8) else { return nil }
        return String(array.dropFirst().dropLast())
    }
}
