import Foundation

/// Builders for the JSON Schemas of the tool inputs, and the validator that
/// checks the arguments against them before a tool runs.
///
/// Only the part of JSON Schema the tools use is covered — `type`,
/// `properties`, `required`, `additionalProperties: false`, `enum`, bounds,
/// lengths, `pattern`, `items` — which is exactly what lets a wrong call come
/// back as a precise message instead of an obscure failure further down.
enum Schema {
    static func object(_ properties: [(String, JSON)], required: [String] = [],
                       description: String? = nil) -> JSON {
        var out: JSON = ["type": "object", "properties": .object(properties)]
        if !required.isEmpty { out.set("required", .array(required.map { .string($0) })) }
        out.set("additionalProperties", false)
        if let description { out.set("description", .string(description)) }
        return out
    }

    static func string(_ description: String, enum values: [String]? = nil,
                       minLength: Int? = nil, maxLength: Int? = nil,
                       pattern: String? = nil) -> JSON {
        var out: JSON = ["type": "string", "description": .string(description)]
        if let values { out.set("enum", .array(values.map { .string($0) })) }
        if let minLength { out.set("minLength", .int(minLength)) }
        if let maxLength { out.set("maxLength", .int(maxLength)) }
        if let pattern { out.set("pattern", .string(pattern)) }
        return out
    }

    static func integer(_ description: String, minimum: Int? = nil, maximum: Int? = nil) -> JSON {
        var out: JSON = ["type": "integer", "description": .string(description)]
        if let minimum { out.set("minimum", .int(minimum)) }
        if let maximum { out.set("maximum", .int(maximum)) }
        return out
    }

    static func number(_ description: String, minimum: Double? = nil, maximum: Double? = nil) -> JSON {
        var out: JSON = ["type": "number", "description": .string(description)]
        if let minimum { out.set("minimum", .number(minimum)) }
        if let maximum { out.set("maximum", .number(maximum)) }
        return out
    }

    static func boolean(_ description: String) -> JSON {
        ["type": "boolean", "description": .string(description)]
    }

    static func array(_ items: JSON, description: String,
                      minItems: Int? = nil, maxItems: Int? = nil) -> JSON {
        var out: JSON = ["type": "array", "items": items, "description": .string(description)]
        if let minItems { out.set("minItems", .int(minItems)) }
        if let maxItems { out.set("maxItems", .int(maxItems)) }
        return out
    }

    /// A `#RRGGBB` colour, the only form the theme tools accept.
    static func color(_ description: String) -> JSON {
        string(description, pattern: "^#[A-Fa-f0-9]{6}$")
    }

    static let documentID = string("The documentID returned by open_document.",
                                   pattern: "^[0-9A-Fa-f-]{36}$")

    // MARK: - Validation

    /// The problems of `value` against `schema`, each with the path that has it.
    /// Empty means valid.
    static func validate(_ value: JSON, against schema: JSON, path: String = "arguments") -> [String] {
        var problems: [String] = []

        if let type = schema["type"]?.stringValue, !matches(value, type: type) {
            return ["\(path): expected \(type), got \(describe(value))"]
        }
        if let values = schema["enum"]?.arrayValue, !values.contains(value) {
            let list = values.map { $0.serialized }.joined(separator: ", ")
            problems.append("\(path): must be one of \(list)")
        }
        if let constant = schema["const"], constant != value {
            problems.append("\(path): must be \(constant.serialized)")
        }

        switch value {
        case .number(let n):
            if let minimum = schema["minimum"]?.doubleValue, n < minimum {
                problems.append("\(path): must be ≥ \(JSON.format(minimum))")
            }
            if let maximum = schema["maximum"]?.doubleValue, n > maximum {
                problems.append("\(path): must be ≤ \(JSON.format(maximum))")
            }
        case .string(let s):
            if let minimum = schema["minLength"]?.intValue, s.count < minimum {
                problems.append("\(path): must have at least \(minimum) characters")
            }
            if let maximum = schema["maxLength"]?.intValue, s.count > maximum {
                problems.append("\(path): must have at most \(maximum) characters")
            }
            if let pattern = schema["pattern"]?.stringValue,
               let regex = try? NSRegularExpression(pattern: pattern),
               regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) == nil {
                problems.append("\(path): «\(s)» does not match \(pattern)")
            }
        case .array(let items):
            if let minimum = schema["minItems"]?.intValue, items.count < minimum {
                problems.append("\(path): must have at least \(minimum) items")
            }
            if let maximum = schema["maxItems"]?.intValue, items.count > maximum {
                problems.append("\(path): must have at most \(maximum) items")
            }
            if let itemSchema = schema["items"] {
                for (index, item) in items.enumerated() {
                    problems += validate(item, against: itemSchema, path: "\(path)[\(index)]")
                }
            }
        case .object(let pairs):
            let properties = schema["properties"]?.objectValue ?? []
            for name in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
            where !pairs.contains(where: { $0.0 == name }) {
                problems.append("\(path): missing required property «\(name)»")
            }
            for (key, item) in pairs {
                if let propertySchema = properties.first(where: { $0.0 == key })?.1 {
                    problems += validate(item, against: propertySchema, path: "\(path).\(key)")
                } else if schema["additionalProperties"] == .bool(false) {
                    let known = properties.map(\.0).joined(separator: ", ")
                    problems.append("\(path): unknown property «\(key)»"
                                    + (known.isEmpty ? "" : " (known: \(known))"))
                }
            }
        default:
            break
        }
        return problems
    }

    private static func matches(_ value: JSON, type: String) -> Bool {
        switch (type, value) {
        case ("object", .object), ("array", .array), ("string", .string),
             ("boolean", .bool), ("null", .null), ("number", .number):
            return true
        case ("integer", .number):
            return value.intValue != nil
        default:
            return false
        }
    }

    private static func describe(_ value: JSON) -> String {
        switch value {
        case .null: return "null"
        case .bool: return "a boolean"
        case .number: return "a number"
        case .string: return "a string"
        case .array: return "an array"
        case .object: return "an object"
        }
    }
}
