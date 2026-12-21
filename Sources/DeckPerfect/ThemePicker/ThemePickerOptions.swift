import Foundation

/// The command line of `deckperfect <deck> --choose-theme`. Only what changes
/// the previews is accepted beside it: anything else is a mistake worth
/// stopping for, as with `--mcp`.
public struct ThemePickerOptions: Equatable {
    public var input: URL
    /// `--preview-slides 2,5,7`: 1-based, at most three.
    public var slideNumbers: [Int]?
    public var aspectRatio: AspectRatio?
    public var engines: URL?
    public var fontSubstitutions: [String: String] = [:]
    public var usesOpenFontCatalog = true

    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    public init(input: URL) {
        self.input = input
    }

    public static func parse(_ arguments: [String]) throws -> ThemePickerOptions {
        var input: String?
        var options = ThemePickerOptions(input: URL(fileURLWithPath: "/"))
        var index = 0
        func next(_ flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw Failure(description: "\(flag) requires a value") }
            return arguments[index]
        }
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--choose-theme":
                break
            case "--preview-slides":
                let raw = try next(argument)
                let numbers = raw.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard !numbers.isEmpty, numbers.count <= 3, numbers.allSatisfy({ ($0 ?? 0) >= 1 }) else {
                    throw Failure(description: "--preview-slides wants up to three slide numbers ≥ 1,"
                                  + " comma-separated, got '\(raw)'")
                }
                options.slideNumbers = numbers.compactMap { $0 }
            case "-a", "--aspect":
                let raw = try next(argument)
                guard let ratio = AspectRatio(rawValue: raw) else {
                    throw Failure(description: "--aspect accepts 16:9 or 4:3, got '\(raw)'")
                }
                options.aspectRatio = ratio
            case "--engines":
                options.engines = URL(fileURLWithPath: (try next(argument) as NSString).expandingTildeInPath)
            case "--substitute-font":
                let raw = try next(argument)
                guard let separator = raw.firstIndex(of: "=") else {
                    throw Failure(description: "--substitute-font wants 'Name=Substitute'")
                }
                options.fontSubstitutions[String(raw[..<separator])] = String(raw[raw.index(after: separator)...])
            case "--no-open-fonts":
                options.usesOpenFontCatalog = false
            default:
                if argument.hasPrefix("-") {
                    throw Failure(description: "--choose-theme accepts only --preview-slides, -a, --engines,"
                                  + " --substitute-font and --no-open-fonts beside it, got '\(argument)'")
                }
                guard input == nil else {
                    throw Failure(description: "one deck at a time: got '\(input!)' and '\(argument)'")
                }
                input = argument
            }
            index += 1
        }
        guard let input else { throw Failure(description: "the input Markdown file is missing") }
        options.input = URL(fileURLWithPath: input)
        return options
    }
}
