import Foundation

/// The column types a chart can declare with `dataTypes`.
///
/// Without a declaration, CSV values are inferred — numbers, booleans,
/// strings, null for empty cells — which is right most of the time and wrong
/// exactly when it matters: an identifier like `0001` becomes the number 1, a
/// date stays a string and the axis comes out ordinal. Declaring the column
/// settles it.
public enum PlotDataType: String, CaseIterable {
    /// Kept as written: leading zeros and empty CSV cells included.
    case string
    /// A finite decimal or scientific value.
    case number
    /// `true`/`false`, in any case.
    case boolean
    /// `YYYY-MM-DD` at midnight UTC, or an ISO timestamp with an explicit zone.
    case date
}

/// Reads the datasets of the charts: CSV and JSON files, inline arrays, and the
/// typing of their columns.
///
/// The output is what crosses into JavaScript: arrays of JSON objects. JSON has
/// no dates, so a typed date travels as `{"$date": <milliseconds since the
/// epoch>}` and the page turns it back into a `Date` (see
/// `PlotDataLoader.dateMarker`).
public enum PlotDataLoader {
    /// The key of the object a date travels in.
    public static let dateMarker = "$date"

    public struct DataError: Error, CustomStringConvertible {
        public var message: String
        public var description: String { message }
        public init(_ message: String) { self.message = message }
    }

    // MARK: - Files

    /// Loads a `.csv` or `.json` file and types it. `reference` is the name the
    /// author wrote: error messages quote it, not the absolute path.
    public static func load(_ url: URL, reference: String,
                            types: [String: PlotDataType] = [:]) throws -> [[String: Any]] {
        let suffix = url.pathExtension.lowercased()
        guard suffix == "csv" || suffix == "json" else {
            throw DataError("«\(reference)» must have a .csv or .json extension")
        }
        guard let data = try? Data(contentsOf: url) else {
            throw DataError("data file not found: «\(reference)»")
        }
        if suffix == "json" {
            return try rows(fromJSON: data, types: types, source: reference)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw DataError("«\(reference)» is not UTF-8 text")
        }
        return try rows(fromCSV: text, types: types, source: reference)
    }

    // MARK: - CSV

    /// The cells of a CSV, header included: quotes, doubled quotes inside
    /// quotes, commas and line breaks inside quoted fields, CRLF endings.
    /// Blank lines are skipped. `nil` when there is not even a header.
    public static func records(fromCSV text: String) -> [[String]]? {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = Array(text).makeIterator()
        var pending: Character?

        func endField() { row.append(field); field = "" }
        func endRow() {
            endField()
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }

        while let character = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if character == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"" where field.isEmpty: quoted = true
            case ",": endField()
            case "\r": break
            case "\r\n", "\n": endRow()
            default: field.append(character)
            }
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        // A leading byte-order mark would end up glued to the first column name.
        if var header = rows.first, let first = header.first, first.hasPrefix("\u{FEFF}") {
            header[0] = String(first.dropFirst())
            rows[0] = header
        }
        return rows.isEmpty ? nil : rows
    }

    /// A CSV with a header row, as typed records.
    public static func rows(fromCSV text: String, types: [String: PlotDataType] = [:],
                            source: String = "CSV") throws -> [[String: Any]] {
        guard let records = records(fromCSV: text), let header = records.first,
              !(header.count == 1 && header[0].trimmingCharacters(in: .whitespaces).isEmpty) else {
            throw DataError("«\(source)» has no header row")
        }
        try checkColumns(types, available: header, source: source)
        var out: [[String: Any]] = []
        for (offset, values) in records.dropFirst().enumerated() {
            var record: [String: Any] = [:]
            for (index, name) in header.enumerated() {
                let raw = index < values.count ? values[index] : ""
                if let type = types[name] {
                    record[name] = try typed(raw, as: type, column: name, row: offset + 1,
                                             source: source)
                } else {
                    record[name] = inferred(raw)
                }
            }
            out.append(record)
        }
        return out
    }

    /// The value of an untyped CSV cell: numbers, booleans, strings, null when
    /// empty. Plot picks its scales from the type, so a column of numbers read
    /// as strings would give the wrong chart.
    public static func inferred(_ raw: String) -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return NSNull() }
        if let number = number(trimmed) { return number }
        if trimmed == "true" { return true }
        if trimmed == "false" { return false }
        return raw
    }

    // MARK: - JSON

    /// A JSON dataset: an array of objects, or an object with a `data` array.
    public static func rows(fromJSON data: Data, types: [String: PlotDataType] = [:],
                            source: String = "JSON") throws -> [[String: Any]] {
        guard let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw DataError("«\(source)» is not valid JSON")
        }
        let array: Any
        if let object = parsed as? [String: Any] {
            guard let inner = object["data"] else {
                throw DataError("«\(source)» must contain an array of objects or an object with a «data» array")
            }
            array = inner
        } else {
            array = parsed
        }
        guard let list = array as? [Any] else {
            throw DataError("«\(source)» must contain an array of objects or an object with a «data» array")
        }
        return try typedRows(list, types: types, source: source)
    }

    /// Types an array that is already JSON: inline `data`, or the content of a
    /// JSON file. Without declared types it is returned as it is — inline data
    /// may legitimately be an array of numbers (`"data": [0]` for a rule).
    public static func typedRows(_ list: [Any], types: [String: PlotDataType],
                                 source: String) throws -> [[String: Any]] {
        var out: [[String: Any]] = []
        var columns: Set<String> = []
        for (offset, element) in list.enumerated() {
            guard var record = element as? [String: Any] else {
                throw DataError("«\(source)», row \(offset + 1): not an object")
            }
            columns.formUnion(record.keys)
            for (name, type) in types {
                guard let value = record[name] else { continue }
                record[name] = try typed(json: value, as: type, column: name, row: offset + 1,
                                         source: source)
            }
            out.append(record)
        }
        if !list.isEmpty { try checkColumns(types, available: Array(columns), source: source) }
        return out
    }

    // MARK: - Typing

    /// Parses a `dataTypes` object: `{"column": "number", ...}`.
    public static func types(from value: Any?, source: String) throws -> [String: PlotDataType] {
        guard let value else { return [:] }
        guard let object = value as? [String: Any] else {
            throw DataError("«dataTypes» of \(source) must be an object of column → type")
        }
        var out: [String: PlotDataType] = [:]
        for (column, raw) in object {
            guard let name = raw as? String, let type = PlotDataType(rawValue: name.lowercased()) else {
                throw DataError("«dataTypes» of \(source): unknown type «\(raw)» for column «\(column)»"
                    + " — use string, number, boolean or date")
            }
            out[column] = type
        }
        return out
    }

    private static func checkColumns(_ types: [String: PlotDataType], available: [String],
                                     source: String) throws {
        let known = Set(available)
        for column in types.keys.sorted() where !known.contains(column) {
            throw DataError("«\(source)»: column «\(column)» declared in dataTypes is not in the data")
        }
    }

    /// A CSV cell of a declared type.
    static func typed(_ raw: String, as type: PlotDataType, column: String, row: Int,
                      source: String) throws -> Any {
        if type == .string { return raw }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return NSNull() }
        return try typed(json: trimmed, as: type, column: column, row: row, source: source)
    }

    /// A JSON value of a declared type. `null` stays `null` for every type.
    static func typed(json value: Any, as type: PlotDataType, column: String, row: Int,
                      source: String) throws -> Any {
        if value is NSNull { return value }
        func invalid(_ what: String) -> DataError {
            DataError("«\(source)», column «\(column)», row \(row): «\(value)» is not \(what)")
        }
        let isBoolean = (value as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
        switch type {
        case .string:
            if let string = value as? String { return string }
            if isBoolean, let flag = value as? Bool { return flag ? "true" : "false" }
            if let number = value as? NSNumber { return number.stringValue }
            throw invalid("a string")
        case .number:
            if !isBoolean, let number = value as? NSNumber, number.doubleValue.isFinite {
                return number.doubleValue
            }
            if let string = value as? String,
               let number = number(string.trimmingCharacters(in: .whitespaces)) { return number }
            throw invalid("a number")
        case .boolean:
            if isBoolean, let flag = value as? Bool { return flag }
            if let string = value as? String {
                switch string.trimmingCharacters(in: .whitespaces).lowercased() {
                case "true": return true
                case "false": return false
                default: break
                }
            }
            throw invalid("a boolean (true or false)")
        case .date:
            if let string = value as? String, let date = date(string.trimmingCharacters(in: .whitespaces)) {
                return [dateMarker: (date.timeIntervalSince1970 * 1000).rounded()]
            }
            throw invalid("a date (YYYY-MM-DD, or an ISO timestamp with a time zone)")
        }
    }

    /// A finite decimal or scientific number. `Double(_:)` alone would also take
    /// `inf`, `nan` and hexadecimal.
    public static func number(_ text: String) -> Double? {
        guard text.range(of: #"^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$"#,
                         options: .regularExpression) != nil,
              let value = Double(text), value.isFinite else { return nil }
        return value
    }

    /// `YYYY-MM-DD` at midnight UTC, or an ISO 8601 timestamp that states its
    /// zone (`Z` or `±hh:mm`). A timestamp without a zone is refused: its
    /// meaning would depend on the machine the deck is rendered on.
    public static func date(_ text: String) -> Date? {
        if text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let parts = text.split(separator: "-").compactMap { Int($0) }
            var components = DateComponents()
            components.year = parts[0]
            components.month = parts[1]
            components.day = parts[2]
            guard components.isValidDate(in: calendar) else { return nil }
            return calendar.date(from: components)
        }
        guard text.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$"#,
                         options: .regularExpression) != nil else { return nil }
        var normalized = text
        // Without seconds the formatter refuses: they are added.
        if text.range(of: #"T\d{2}:\d{2}(Z|[+-])"#, options: .regularExpression) != nil {
            normalized = text.replacingOccurrences(
                of: #"T(\d{2}:\d{2})"#, with: "T$1:00", options: .regularExpression)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: normalized) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: normalized)
    }
}
