import Foundation

/// A `plot` fence, read and checked: what the page will execute.
///
/// The fence holds JSON, not JavaScript. At the top level it carries Plot's own
/// options (`width`, `height`, `x`, `y`, `color`, `title`, `subtitle`,
/// `caption`, …), an optional shared `data`/`dataFile`/`dataTypes`, and
/// `marks`: each one a `type`, optional `data`/`dataFile`/`dataTypes`, an
/// optional `transform` and `options`.
///
/// Everything that can fail with a message the author understands fails here,
/// in Swift, before the page is involved: files that are not there, values that
/// do not match their declared type, marks and transforms that do not exist,
/// columns that are not in the data. The page then only executes, and its
/// errors are the rare ones Plot raises on its own.
///
/// The result, `request`, is the object `window.deckperfectPlot` receives:
///
/// ```json
/// {"options": {...}, "data": [...], "marks": [
///   {"type": "barY", "data": [...], "inherit": false,
///    "transform": {"type": "groupX", "outputs": {"y": "sum"}},
///    "options": {...}}]}
/// ```
///
/// A mark with no data of its own is sent with `"inherit": true` and takes the
/// top-level `data` in the page: the rows are not copied once per mark.
public struct PlotSpec {
    public var request: [String: Any]
    /// The dataset files the chart reads, resolved. Live presentation watches
    /// them; TextBundle conversion copies them.
    public var datasets: [URL]

    public struct SpecError: Error, CustomStringConvertible {
        public var message: String
        public var description: String { message }
        public init(_ message: String) { self.message = message }
    }

    /// The marks the static render supports.
    public static let supportedMarks: Set<String> = [
        "area", "areaX", "areaY", "arrow", "auto", "axisX", "axisY", "axisFx", "axisFy",
        "barX", "barY", "bollingerX", "bollingerY", "boxX", "boxY", "cell", "cellX", "cellY",
        "circle", "cluster", "contour", "delaunayLink", "delaunayMesh", "density",
        "differenceX", "differenceY", "dot", "dotX", "dotY", "frame", "geo", "graticule",
        "gridX", "gridY", "gridFx", "gridFy", "hexagon", "hexgrid", "hull", "line", "lineX",
        "lineY", "linearRegressionX", "linearRegressionY", "link", "rect", "rectX", "rectY",
        "ruleX", "ruleY", "sphere", "spike", "text", "textX", "textY", "tickX", "tickY",
        "tree", "vector", "vectorX", "vectorY", "voronoi", "voronoiMesh",
    ]

    /// Marks Plot has but a static vector figure cannot carry: interaction,
    /// canvas-backed rasters, embedded images, pattern-based waffles.
    public static let unsupportedMarks: Set<String> = [
        "tip", "pointer", "crosshair", "crosshairX", "crosshairY", "raster", "image",
        "waffleX", "waffleY",
    ]

    /// Marks that take options only: they never inherit the top-level data.
    public static let optionsOnlyMarks: Set<String> = ["frame", "graticule", "sphere"]

    public static let transforms: Set<String> = ["groupX", "groupY", "binX", "binY"]
    public static let reducers: Set<String> = ["count", "sum", "mean"]

    /// The channel options that name a column when they are strings. `fill`,
    /// `stroke` and `symbol` are left out: a string there may be a constant.
    static let columnChannels = ["x", "y", "x1", "x2", "y1", "y2", "fx", "fy", "z", "r", "text"]

    // MARK: - Preparing

    public static func prepare(_ definition: String, baseURL: URL) throws -> PlotSpec {
        guard let data = definition.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            throw SpecError("the specification is not valid JSON")
        }
        guard var root = parsed as? [String: Any] else {
            throw SpecError("the specification must be a JSON object")
        }
        var datasets: [URL] = []

        // The shared data first: the marks may inherit it.
        let top = try loadData(in: root, baseURL: baseURL, source: "the chart", datasets: &datasets)
        root.removeValue(forKey: "dataFile")
        root.removeValue(forKey: "dataTypes")
        if let top { root["data"] = top } else { root.removeValue(forKey: "data") }

        guard let rawMarks = root["marks"] as? [Any] else {
            throw SpecError(root["marks"] == nil
                ? "the specification has no «marks»" : "«marks» must be a list")
        }
        var marks: [[String: Any]] = []
        for (offset, raw) in rawMarks.enumerated() {
            guard var mark = raw as? [String: Any] else {
                throw SpecError("mark \(offset + 1) is not an object")
            }
            guard let type = mark["type"] as? String else {
                throw SpecError("mark \(offset + 1) has no «type»")
            }
            let label = "mark \(offset + 1) («\(type)»)"
            if unsupportedMarks.contains(type) {
                throw SpecError("\(label): unsupported in a static chart")
            }
            guard supportedMarks.contains(type) else {
                throw SpecError("\(label): unknown mark type «\(type)»")
            }
            if let options = mark["options"], !(options is [String: Any]) {
                throw SpecError("\(label): «options» must be an object")
            }
            let options = mark["options"] as? [String: Any] ?? [:]

            let own = try loadData(in: mark, baseURL: baseURL, source: label, datasets: &datasets)
            mark.removeValue(forKey: "dataFile")
            mark.removeValue(forKey: "dataTypes")
            if let own {
                mark["data"] = own
                mark["inherit"] = false
            } else {
                mark.removeValue(forKey: "data")
                mark["inherit"] = top != nil && !optionsOnlyMarks.contains(type)
            }

            if let transform = mark["transform"] {
                try checkTransform(transform, options: options, label: label)
            }
            let effective = own ?? (mark["inherit"] as? Bool == true ? top : nil)
            if let rows = effective as? [[String: Any]] {
                try checkColumns(options, rows: rows, label: label)
            }
            mark["options"] = options
            marks.append(mark)
        }
        root["marks"] = marks

        // The x order rule works on the author's shape; then the shape is split.
        root = preservingSourceOrder(root) as? [String: Any] ?? root
        var options = root
        options.removeValue(forKey: "marks")
        options.removeValue(forKey: "data")
        var request: [String: Any] = ["options": options, "marks": marks]
        if let top { request["data"] = top }

        var unique: [URL] = []
        for url in datasets where !unique.contains(url) { unique.append(url) }
        return PlotSpec(request: request, datasets: unique)
    }

    /// `dataFile` wins over `data`; a `data` written as a string is the older
    /// spelling of `dataFile`. Inline arrays are typed with `dataTypes` too.
    private static func loadData(in object: [String: Any], baseURL: URL, source: String,
                                 datasets: inout [URL]) throws -> Any? {
        let types: [String: PlotDataType]
        do {
            types = try PlotDataLoader.types(from: object["dataTypes"], source: source)
        } catch let error as PlotDataLoader.DataError {
            throw SpecError(error.message)
        }
        let reference = (object["dataFile"] as? String) ?? (object["data"] as? String)
        if object["dataFile"] != nil, !(object["dataFile"] is String) {
            throw SpecError("«dataFile» of \(source) must be a file name")
        }
        do {
            if let reference {
                let url = try resolve(reference, baseURL: baseURL)
                datasets.append(url)
                return try PlotDataLoader.load(url, reference: reference, types: types)
            }
            if let inline = object["data"] {
                guard let list = inline as? [Any] else {
                    throw SpecError("«data» of \(source) must be a list or a file name")
                }
                if types.isEmpty { return list }
                return try PlotDataLoader.typedRows(list, types: types, source: "data of \(source)")
            }
        } catch let error as PlotDataLoader.DataError {
            throw SpecError(error.message)
        }
        return nil
    }

    private static func checkTransform(_ value: Any, options: [String: Any], label: String) throws {
        guard let transform = value as? [String: Any] else {
            throw SpecError("\(label): «transform» must be an object with «type» and «outputs»"
                + " — one transform per mark, no chaining")
        }
        guard let type = transform["type"] as? String, transforms.contains(type) else {
            throw SpecError("\(label): unsupported transform «\(transform["type"] ?? "")»"
                + " — use groupX, groupY, binX or binY")
        }
        guard let outputs = transform["outputs"] as? [String: Any], !outputs.isEmpty else {
            throw SpecError("\(label): the \(type) transform needs «outputs», e.g. {\"y\": \"count\"}")
        }
        for (channel, reducer) in outputs.sorted(by: { $0.key < $1.key }) {
            guard let name = reducer as? String, reducers.contains(name) else {
                throw SpecError("\(label): unsupported reducer «\(reducer)» for «\(channel)»"
                    + " — use count, sum or mean")
            }
            if name != "count", options[channel] == nil {
                throw SpecError("\(label): the «\(name)» reducer needs an input channel «\(channel)» in options")
            }
        }
    }

    private static func checkColumns(_ options: [String: Any], rows: [[String: Any]],
                                     label: String) throws {
        guard !rows.isEmpty else { return }
        var columns: Set<String> = []
        for row in rows { columns.formUnion(row.keys) }
        for channel in columnChannels {
            guard let column = options[channel] as? String, !columns.contains(column) else { continue }
            throw SpecError("\(label): column «\(column)» (option «\(channel)») is not in the data")
        }
    }

    // MARK: - Files

    /// The file a dataset reference points to: absolute, `~`, or relative to
    /// the presentation. In a TextBundle a name that is not next to the text is
    /// also looked up in `assets/plot-data/` and `assets/`.
    public static func resolve(_ reference: String, baseURL: URL) throws -> URL {
        if reference.contains("://") {
            throw SpecError("«\(reference)»: remote data is not supported, use a local file")
        }
        let expanded = (reference as NSString).expandingTildeInPath
        let primary = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : baseURL.appendingPathComponent(expanded)
        let manager = FileManager.default
        if manager.fileExists(atPath: primary.path) { return primary.standardizedFileURL }
        if baseURL.pathExtension.lowercased() == "textbundle" {
            let name = (expanded as NSString).lastPathComponent
            for candidate in [baseURL.appendingPathComponent("assets/plot-data/\(name)"),
                              baseURL.appendingPathComponent("assets/\(name)")]
            where manager.fileExists(atPath: candidate.path) {
                return candidate.standardizedFileURL
            }
        }
        return primary.standardizedFileURL
    }

    /// The dataset files a fence refers to, without loading anything: what the
    /// live presentation watches. A broken specification refers to nothing.
    public static func datasetReferences(in definition: String, baseURL: URL) -> [URL] {
        datasetNames(in: definition).compactMap { try? resolve($0, baseURL: baseURL) }
    }

    /// The dataset names exactly as written in a fence: `dataFile`, or a `data`
    /// string, at the top level and on the marks.
    public static func datasetNames(in definition: String) -> [String] {
        guard let data = definition.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var names: [String] = []
        func collect(_ object: [String: Any]) {
            if let name = (object["dataFile"] as? String) ?? (object["data"] as? String),
               !names.contains(name) {
                names.append(name)
            }
        }
        collect(root)
        for mark in root["marks"] as? [[String: Any]] ?? [] { collect(mark) }
        return names
    }

    // MARK: - The x order

    /// Pins the domain of the x axis to the order the data is written in.
    ///
    /// Observable Plot sorts ordinal domains by itself, and on a column of months
    /// that gives «Apr, Feb, Jan, Jun» — correct for the library, wrong on a
    /// slide. Whoever wants the ordering of the library declares
    /// `"x": { "domain": [...] }` and this rule steps aside. Marks without data
    /// of their own read the top-level `data`.
    public static func preservingSourceOrder(_ value: Any) -> Any {
        guard var root = value as? [String: Any],
              let marks = root["marks"] as? [[String: Any]] else { return value }
        var axis = root["x"] as? [String: Any] ?? [:]
        guard axis["domain"] == nil, axis["type"] == nil else { return value }
        let shared = root["data"] as? [[String: Any]]

        var domain: [String] = []
        var seen: Set<String> = []
        for mark in marks {
            guard let options = mark["options"] as? [String: Any],
                  let column = options["x"] as? String,
                  let rows = (mark["data"] as? [[String: Any]])
                    ?? (mark["data"] == nil && mark["inherit"] as? Bool != false ? shared : nil)
            else { continue }
            for row in rows {
                guard let label = row[column] as? String else { return value }
                if seen.insert(label).inserted { domain.append(label) }
            }
        }
        guard domain.count > 1 else { return value }
        axis["domain"] = domain
        root["x"] = axis
        return root
    }
}
