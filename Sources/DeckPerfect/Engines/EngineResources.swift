import Foundation

/// Where the JavaScript bundles of the external engines live (MathJax,
/// highlight.js).
///
/// They are not vendored into the repository: they are third-party libraries
/// weighing a few megabytes, and keeping them out leaves the choice of version
/// to the user. `deckperfect` looks for them, in order:
///
/// 1. the directory passed to `--engines`;
/// 2. `DECKPERFECT_ENGINES` in the environment;
/// 3. `Engines/` next to the executable;
/// 4. `Engines/` at the package root, for `swift run`.
///
/// If nothing is found the render carries on anyway, with the fallback output
/// described in `docs/guide/06-fonts-and-engines.md`.
public enum EngineResources {
    /// The files each engine expects, under the name they must carry inside the
    /// engines directory.
    public enum Component: String, CaseIterable {
        case mathJax = "mathjax-svg.js"
        case highlight = "highlight.js"
        case mermaid = "mermaid.js"
        case observablePlot = "observable-plot.js"
        /// The 75 stylesheets of the highlight.js themes, in a subdirectory.
        case highlightStyles = "highlight-styles"
    }

    /// Directory named explicitly on the command line.
    public static var overrideDirectory: URL?

    /// `--engines none` (or `DECKPERFECT_ENGINES=none`) turns the engines off:
    /// it shows how a deck renders on a machine that does not have them.
    public static var isDisabled: Bool {
        overrideDirectory?.lastPathComponent == "none"
            || ProcessInfo.processInfo.environment["DECKPERFECT_ENGINES"] == "none"
    }

    /// The directories to examine, in order of precedence.
    public static var searchPaths: [URL] {
        var paths: [URL] = []
        if let overrideDirectory { paths.append(overrideDirectory) }
        if let raw = ProcessInfo.processInfo.environment["DECKPERFECT_ENGINES"], !raw.isEmpty {
            paths.append(URL(fileURLWithPath: (raw as NSString).expandingTildeInPath))
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath().deletingLastPathComponent()
        paths.append(executable.appendingPathComponent("Engines"))
        // `swift run` leaves the executable in .build/<config>/: the root is three up.
        paths.append(executable.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Engines"))
        paths.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Engines"))
        return paths
    }

    /// The path of a component, or `nil` when it cannot be found.
    public static func url(for component: Component) -> URL? {
        guard !isDisabled else { return nil }
        let manager = FileManager.default
        for directory in searchPaths {
            let candidate = directory.appendingPathComponent(component.rawValue)
            if manager.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// The contents of a textual component.
    public static func source(for component: Component) -> String? {
        guard let url = url(for: component) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// The message to show when an engine is missing: it says what to do.
    public static func missingMessage(_ component: Component, feature: String) -> String {
        "\(feature): engine not available — «\(component.rawValue)» is missing.  "
            + "Point at the directory with --engines, or put it in Engines/ "
            + "next to the executable (see docs/guide/06-fonts-and-engines.md)."
    }
}
