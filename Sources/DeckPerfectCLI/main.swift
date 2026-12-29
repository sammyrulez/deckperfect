import Foundation
import DeckPerfect

let version = "0.1.0"

func usage() -> String {
    """
    deckperfect \(version) — renders a Markdown deck as a PDF.

    USAGE
      deckperfect <input.md|input.textbundle> [-o output.pdf] [options]

    OPTIONS
      -o, --output <file>       Destination PDF (default: the input with a .pdf extension)
      -t, --theme <name>        Bundled theme: \(BuiltInThemes.names.joined(separator: ", "))
          --theme-file <file>   Load an external theme in the JSON theme format (.dstheme)
      -v, --variant <n>         1-based index of the colour variant of the theme
      -a, --aspect <16:9|4:3>   Force the aspect ratio
          --notes               Add a presenter notes page after every slide
          --autoscale           Turn autoscale on for every slide
          --substitute-font <from=to>
                                Substitute an unavailable font (repeatable)
          --no-open-fonts       Turn off the catalogue of free substitutes: missing
                                fonts go straight to the system one
          --debug-frames        Draw the frames of the nodes (layout diagnostics)
          --strict              Exit with code 1 when there are warnings
          --watch               Keep running: every save of the Markdown (or of a chart's
                                dataset) writes the PDF again; with --present, the screens
                                show the new version at the same slide. Stop with ctrl-C
                                (esc with --present)
          --present             Present on screen instead of writing the PDF
                                (-o, --strict, --notes and --debug-frames
                                do not apply)
          --projector-display <n>
                                With --present: the projection display (from 1, as in the menu)
          --notes-display <n>   With --present: the presenter display, with notes and clock
          --transition <name>   With --present: the transition for the slides that declare none
                                (fade, fadeThroughColor, zoom, push, reveal, doorway, cube,
                                crossZoom, dots; fade(0.5), push(vertical))
          --textbundle <out.textbundle>
                                Write a TextBundle (text.md, info.json, assets/) with the
                                images and the chart datasets copied in, instead of the PDF
          --choose-theme        Choose a theme by eye in a window: writes theme: Name, n into
                                the deck (only --preview-slides, -a, --engines,
                                --substitute-font and --no-open-fonts apply)
          --preview-slides <n,n,n>
                                With --choose-theme: the slides to preview (default: chosen)
          --theme-from-pptx <file.pptx|file.potx>
                                Write a theme (.dstheme) with the colours, fonts, type scale
                                and margins of a PowerPoint file; -o sets the destination
                                (default: next to it), --name the theme's name
          --mcp                 Run as a Model Context Protocol server on stdin/stdout
                                (for AI assistants; see README.md, "MCP server")
      -h, --help                Show this message
          --fonts               List the catalogue of free fonts and what is installed
          --version             Show the version

    EXAMPLES
      deckperfect talk.md
      deckperfect talk.md -o build/talk.pdf -t dark -v 2 --autoscale
      deckperfect talk.md --theme-file ~/Themes/Mine.dstheme --substitute-font "Inter-Bold=Helvetica Neue Bold"
      deckperfect talk.md --present
      deckperfect talk.md --watch
      deckperfect talk.md --present --watch
      deckperfect talk.md --textbundle share/talk.textbundle
      deckperfect talk.md --present --projector-display 2 --notes-display 1
      deckperfect talk.md --choose-theme
      deckperfect --fonts
      deckperfect --theme-from-pptx Template.pptx -o Company.dstheme
      deckperfect --mcp
    """
}

/// The options of `--present`. `ignored` lists what the user wrote that has no
/// effect on a presentation: it is reported, not dropped in silence.
struct PresentOptions {
    var projectorDisplay: Int?
    var notesDisplay: Int?
    /// The transition for the slides that do not declare `slide-transition`.
    var defaultTransition: SlideTransition
    /// `--present-control`: the channel the MCP server drives a projector with.
    /// Internal, not in the help: a person has the keyboard.
    var control: Bool
    /// `--watch`: the deck is read again on every save.
    var watch: Bool
    var ignored: [String]
}

struct CLIError: Error, CustomStringConvertible {
    let description: String
}

func parseArguments(_ arguments: [String]) throws -> (input: URL, output: URL,
                                                      config: DeckPerfect.Configuration,
                                                      strict: Bool, present: PresentOptions?,
                                                      textBundle: URL?, watch: Bool) {
    var positional: [String] = []
    var output: URL?
    var config = DeckPerfect.Configuration()
    var strict = false
    var present = false
    var presentControl = false
    var projectorDisplay: Int?
    var notesDisplay: Int?
    var defaultTransition = SlideTransition.none
    var textBundle: URL?
    var watch = false

    var index = 0
    func next(_ flag: String) throws -> String {
        index += 1
        guard index < arguments.count else { throw CLIError(description: "\(flag) requires a value") }
        return arguments[index]
    }

    func displayIndex(_ flag: String) throws -> Int {
        let raw = try next(flag)
        guard let value = Int(raw), value >= 1 else {
            throw CLIError(description: "\(flag) wants an integer ≥ 1, got '\(raw)'")
        }
        return value
    }

    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "-h", "--help":
            print(usage()); exit(0)
        case "--version":
            print(version); exit(0)
        case "-o", "--output":
            output = URL(fileURLWithPath: try next(argument))
        case "-t", "--theme":
            // Case and spaces do not count (`-t Zodiak`); an unknown name is a typo
            // worth stopping for, unlike a deck's `theme:`, which may name a theme
            // that is not bundled and falls back to plain.
            let raw = try next(argument)
            guard let name = BuiltInThemes.canonicalName(raw) else {
                throw CLIError(description: "unknown theme '\(raw)': the bundled themes are "
                               + BuiltInThemes.names.joined(separator: ", "))
            }
            config.themeName = name
        case "--theme-file":
            config.themeFile = URL(fileURLWithPath: try next(argument))
        case "-v", "--variant":
            let raw = try next(argument)
            guard let value = Int(raw), value >= 1 else {
                throw CLIError(description: "--variant wants an integer ≥ 1, got '\(raw)'")
            }
            config.variantIndex = value - 1
        case "-a", "--aspect":
            let raw = try next(argument)
            guard let ratio = AspectRatio(rawValue: raw) else {
                throw CLIError(description: "--aspect accepts 16:9 or 4:3, got '\(raw)'")
            }
            config.aspectRatio = ratio
        case "--notes":
            config.includePresenterNotes = true
        case "--autoscale":
            config.forceAutoscale = true
        case "--debug-frames":
            config.debugFrames = true
        case "--engines":
            EngineResources.overrideDirectory =
                URL(fileURLWithPath: (try next(argument) as NSString).expandingTildeInPath)
        case "--no-open-fonts":
            config.usesOpenFontCatalog = false
        case "--present":
            present = true
        case "--present-control":
            presentControl = true
        case "--projector-display":
            projectorDisplay = try displayIndex(argument)
        case "--notes-display":
            notesDisplay = try displayIndex(argument)
        case "--transition":
            let raw = try next(argument)
            let parsed = SlideTransition.parse(raw)
            if let warning = parsed.warning {
                throw CLIError(description: "--transition: \(warning)")
            }
            defaultTransition = parsed.transition
        case "--strict":
            strict = true
        case "--watch":
            watch = true
        case "--textbundle":
            textBundle = URL(fileURLWithPath: (try next(argument) as NSString).expandingTildeInPath)
        case "--substitute-font":
            let raw = try next(argument)
            guard let separator = raw.firstIndex(of: "=") else {
                throw CLIError(description: "--substitute-font wants 'Name=Substitute'")
            }
            config.fontSubstitutions[String(raw[raw.startIndex..<separator])] =
                String(raw[raw.index(after: separator)...])
        default:
            if argument.hasPrefix("-") {
                throw CLIError(description: "unknown option: \(argument)")
            }
            positional.append(argument)
        }
        index += 1
    }

    guard let first = positional.first else {
        throw CLIError(description: "the input Markdown file is missing")
    }
    let input = URL(fileURLWithPath: first)
    guard FileManager.default.fileExists(atPath: input.path) else {
        throw CLIError(description: "file not found: \(input.path)")
    }
    let destination = output ?? input.deletingPathExtension().appendingPathExtension("pdf")

    if let textBundle {
        if present {
            throw CLIError(description: "--textbundle and --present cannot be used together")
        }
        if watch {
            throw CLIError(description: "--textbundle and --watch cannot be used together")
        }
        guard textBundle.pathExtension.lowercased() == "textbundle" else {
            throw CLIError(description: "--textbundle wants a path ending in .textbundle, got '\(textBundle.path)'")
        }
    }

    var presentOptions: PresentOptions?
    if present {
        var ignored: [String] = []
        if output != nil { ignored.append("-o/--output") }
        if strict { ignored.append("--strict") }
        if config.includePresenterNotes { ignored.append("--notes") }
        if config.debugFrames { ignored.append("--debug-frames") }
        presentOptions = PresentOptions(projectorDisplay: projectorDisplay,
                                        notesDisplay: notesDisplay,
                                        defaultTransition: defaultTransition,
                                        control: presentControl, watch: watch, ignored: ignored)
    } else if projectorDisplay != nil || notesDisplay != nil || defaultTransition.kind != .none {
        FileHandle.standardError.write(Data(("warning: --projector-display, --notes-display and"
            + " --transition only apply with --present: ignored\n").utf8))
    }
    if watch, strict, presentOptions == nil {
        FileHandle.standardError.write(Data(("warning: --strict does not apply to --watch: the"
            + " warnings of every render are printed, and the watch carries on\n").utf8))
    }
    return (input, destination, config, strict, presentOptions, textBundle, watch)
}

// MARK: - Running

/// `--fonts`: shows, for every family the themes ask for, the free substitute
/// and whether it is already installed on this machine.
func printFontCatalog() {
    let resolver = FontResolver.shared
    var installed = 0
    func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
    }
    print("Catalogue of free substitutes — \(OpenFontCatalog.entries.count) entries\n")
    print(pad("theme family", 24) + pad("free substitute", 26)
          + pad("origin", 13) + pad("licence", 20) + "state")
    print(String(repeating: "─", count: 100))
    for entry in OpenFontCatalog.entries {
        let hasOpen = resolver.isInstalled(entry.openFamily)
        if hasOpen { installed += 1 }
        let state: String
        if hasOpen {
            state = "installed"
        } else if let first = entry.systemFallbacks.first(where: { resolver.isInstalled($0) }) {
            state = "fallback → \(first)"
        } else {
            state = "absent"
        }
        print(pad(entry.family, 24) + pad(entry.openFamily, 26)
              + pad(entry.origin.label, 13) + pad(entry.license, 20) + state)
    }
    print("\n\(installed)/\(OpenFontCatalog.entries.count) substitutes already present on the system.")
    let blocked = OpenFontCatalog.entries.filter { $0.origin == .lookalike }
    if !blocked.isEmpty {
        print("\nWith no free equivalent (a look-alike chosen for its likeness):")
        for entry in Set(blocked.map(\.family)).sorted() { print("  · \(entry)") }
    }
    print("\nTo install the missing ones: Scripts/fetch-open-fonts.sh")
}

/// `--theme-from-pptx`: reads a PowerPoint file and writes a `.dstheme`. It
/// accepts `-o/--output` and `--name` beside it and nothing else.
func runPowerPointImport(_ arguments: [String]) -> Never {
    func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
        exit(2)
    }
    var input: URL?
    var output: URL?
    var name: String?
    var index = 0
    func value(_ flag: String) -> String {
        index += 1
        guard index < arguments.count else { fail("\(flag) requires a value") }
        return arguments[index]
    }
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--theme-from-pptx":
            input = URL(fileURLWithPath: (value(argument) as NSString).expandingTildeInPath)
        case "-o", "--output":
            output = URL(fileURLWithPath: (value(argument) as NSString).expandingTildeInPath)
        case "--name":
            name = value(argument)
        default:
            fail("--theme-from-pptx accepts only -o/--output and --name beside it, got '\(argument)'")
        }
        index += 1
    }
    guard let input else { fail("--theme-from-pptx requires a file") }
    guard FileManager.default.fileExists(atPath: input.path) else { fail("file not found: \(input.path)") }
    let destination = output ?? input.deletingPathExtension().appendingPathExtension("dstheme")
    do {
        // The pictures go in a folder named after the theme file, beside it:
        // `Company.dstheme` refers to `Company/background.png`.
        let folder = destination.deletingPathExtension().lastPathComponent
        let result = try PowerPointThemeImporter().importTheme(from: input, name: name, assetFolder: folder)
        let base = destination.deletingLastPathComponent()
        for (relative, data) in result.assets {
            let file = base.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            print("  picture → \(file.path)")
        }
        try result.source.write(to: destination, atomically: true, encoding: .utf8)
        print("«\(result.document.name)» → \(destination.path)")
        for line in result.summary { print("  \(line)") }
        for warning in result.warnings {
            FileHandle.standardError.write(Data("warning: \(warning)\n".utf8))
        }
        print("Use it with: deckperfect talk.md --theme-file \"\(destination.path)\"")
        exit(0)
    } catch {
        fail("\(error)")
    }
}

/// `--mcp`: the Model Context Protocol server on stdio. It accepts
/// `--engines <dir>` beside it and nothing else, so that a mistyped option in
/// a client's configuration is an error and not silently ignored. Stdout
/// belongs to the protocol from here on: messages go to stderr.
func runMCPServer(_ arguments: [String]) -> Never {
    var index = 0
    while index < arguments.count {
        switch arguments[index] {
        case "--mcp":
            break
        case "--engines" where index + 1 < arguments.count:
            index += 1
            EngineResources.overrideDirectory =
                URL(fileURLWithPath: (arguments[index] as NSString).expandingTildeInPath)
        default:
            FileHandle.standardError.write(Data(
                "error: --mcp accepts only --engines <dir> beside it, got '\(arguments[index])'\n".utf8))
            exit(2)
        }
        index += 1
    }
    // `Bundle.main` asks the system for the executable's path: `argv[0]` is a
    // bare name when the client finds `deckperfect` through PATH.
    let server = MCPServer(configuration: MCPServer.Configuration(
        serverVersion: version,
        executableURL: Bundle.main.executableURL?.resolvingSymlinksInPath()))
    FileHandle.standardError.write(Data("deckperfect \(version): MCP server on stdio\n".utf8))
    server.run(transport: StdioTransport())
    exit(0)
}

/// `--choose-theme`: the theme picker window. The choice is written into the
/// deck only if the file did not change while the window was open.
func runThemePicker(_ arguments: [String]) -> Never {
    func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
        exit(code)
    }
    let options: ThemePickerOptions
    do {
        options = try ThemePickerOptions.parse(arguments)
    } catch {
        fail("\(error)", code: 2)
    }
    if let engines = options.engines { EngineResources.overrideDirectory = engines }
    // A `.textbundle` is read, and written, through its `text.md`.
    let file = TextBundle.markdownFile(for: options.input)
    guard let data = FileManager.default.contents(atPath: file.path),
          let source = String(data: data, encoding: .utf8) else {
        fail("cannot read \(file.path) as UTF-8 text", code: 2)
    }
    // A deck whose theme cannot be written is better known before choosing.
    do {
        _ = try ThemeDirectiveWriter.rewrite(source, name: "Plain", variant: 1)
    } catch {
        fail("\(error)", code: 2)
    }
    var deck = DeckParser().parse(source, baseURL: file.deletingLastPathComponent())
    if let ratio = options.aspectRatio { deck.options.aspectRatio = ratio }
    guard !deck.slides.isEmpty else { fail("\(file.lastPathComponent) has no slides", code: 2) }
    let samples: [Int]
    if let numbers = options.slideNumbers {
        if let wrong = numbers.first(where: { $0 > deck.slides.count }) {
            fail("--preview-slides: slide \(wrong) does not exist, the deck has \(deck.slides.count)", code: 2)
        }
        samples = numbers.map { $0 - 1 }
    } else {
        samples = ThemeSampleSlides.pick(deck)
    }
    FontResolver.shared.reset()
    FontResolver.shared.substitutions = options.fontSubstitutions
    FontResolver.shared.usesOpenFontCatalog = options.usesOpenFontCatalog

    do {
        let outcome = try ThemePickerApp.run(deck: deck, images: ImageLoader(baseURL: file.deletingLastPathComponent()),
                                             samples: samples)
        guard case .chosen(let name, let variant) = outcome else { exit(0) }
        let (result, _) = try ThemeDirectiveWriter.write(to: file, name: name, variant: variant,
                                                         expectedRevision: ThemeDirectiveWriter.revision(of: data))
        print("\(result.line) → \(file.path)")
        exit(0)
    } catch {
        fail("\(error)", code: 1)
    }
}

/// Prints the result of a render: the summary on stdout, the warnings on
/// stderr. Returns how many warnings there were, for `--strict`.
@discardableResult
func printReport(_ report: RenderReport, output: URL, prefix: String = "") -> Int {
    print("\(prefix)\(report.slidesRendered) slides → \(output.path)")

    var issues = 0
    for warning in report.warnings {
        let where_ = warning.slideIndex.map { "slide \($0): " } ?? ""
        FileHandle.standardError.write(Data("warning: \(where_)\(warning.message)\n".utf8))
        issues += 1
    }
    var needsOpenFonts = false
    for resolution in report.fontResolutions {
        if resolution.isGenericFallback || resolution.origin == .systemFallback { needsOpenFonts = true }
        let how = resolution.isGenericFallback
            ? "system font (no known substitute)"
            : "\(resolution.resolved)\(resolution.origin.map { " — \($0.label)" } ?? "")"
        FileHandle.standardError.write(Data(
            "warning: font not installed \(resolution.requested) → \(how)\n".utf8))
        issues += 1
    }
    if needsOpenFonts {
        FileHandle.standardError.write(Data(
            "hint: Scripts/fetch-open-fonts.sh --install installs the free substitutes\n".utf8))
    }
    if !report.missingImages.isEmpty {
        FileHandle.standardError.write(Data(
            "warning: images not found: \(report.missingImages.joined(separator: ", "))\n".utf8))
        issues += 1
    }
    if !report.unsupportedResources.isEmpty {
        FileHandle.standardError.write(Data(
            "warning: unsupported resources: \(report.unsupportedResources.joined(separator: ", "))\n".utf8))
        issues += 1
    }
    return issues
}

/// `--watch` without `--present`: writes the PDF, then again on every save of
/// the Markdown or of a chart's dataset, until ctrl-C. A render that fails —
/// a theme file gone, a path that cannot be written — is reported and the
/// watch carries on: the next save may fix it.
func watchAndRender(input: URL, output: URL, config: DeckPerfect.Configuration) -> Never {
    // A process that keeps running prints as it goes, even into a pipe or a file.
    setvbuf(stdout, nil, _IOLBF, 0)
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    func renderOnce() {
        do {
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let report = try DeckPerfect.render(markdownAt: input, to: output, configuration: config)
            printReport(report, output: output, prefix: "[\(clock.string(from: Date()))] ")
        } catch {
            FileHandle.standardError.write(Data(
                "[\(clock.string(from: Date()))] error: \(error) — still watching\n".utf8))
        }
    }
    renderOnce()
    let watcher = DeckWatcher(files: { DeckPerfect.sourceFiles(markdownAt: input) }) { changes in
        // Removed and not back yet: there is nothing to render. The return is
        // a change of its own.
        guard changes.values.contains(where: { $0 != .removed }) else {
            for file in changes.keys {
                FileHandle.standardError.write(Data("removed: \(file.path) — waiting for it\n".utf8))
            }
            return
        }
        renderOnce()
    }
    watcher.start()
    let names = watcher.watched.map(\.lastPathComponent).joined(separator: ", ")
    FileHandle.standardError.write(Data("watching \(names) — ctrl-C to stop\n".utf8))
    // The watcher's timers and the file-system sources run on the main run loop.
    withExtendedLifetime(watcher) { RunLoop.main.run() }
    exit(0)
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("--mcp") {
    runMCPServer(arguments)
}
if arguments.contains("--theme-from-pptx") {
    runPowerPointImport(arguments)
}
if arguments.contains("--choose-theme") {
    runThemePicker(arguments)
}
if arguments.contains("--fonts") {
    printFontCatalog()
    exit(0)
}
if arguments.isEmpty {
    print(usage())
    exit(1)
}

do {
    let (input, output, config, strict, present, textBundle, watch) = try parseArguments(arguments)
    if let textBundle {
        let conversion = try TextBundle.write(markdownAt: input, to: textBundle)
        print("\(conversion.datasetCount) datasets, \(conversion.imageCount) images → \(textBundle.path)")
        for warning in conversion.warnings {
            FileHandle.standardError.write(Data("warning: \(warning)\n".utf8))
        }
        exit(strict && !conversion.warnings.isEmpty ? 1 : 0)
    }
    if let present {
        for option in present.ignored {
            FileHandle.standardError.write(Data(
                "warning: \(option) does not apply to --present: ignored\n".utf8))
        }
        try DeckPerfect.present(markdownAt: input, configuration: config,
                               projectorDisplay: present.projectorDisplay,
                               notesDisplay: present.notesDisplay,
                               defaultTransition: present.defaultTransition,
                               control: present.control, watch: present.watch)
        exit(0)
    }
    if watch {
        watchAndRender(input: input, output: output, config: config)
    }
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    let report = try DeckPerfect.render(markdownAt: input, to: output, configuration: config)
    let issues = printReport(report, output: output)
    exit(strict && issues > 0 ? 1 : 0)
} catch let error as CLIError {
    FileHandle.standardError.write(Data("error: \(error.description)\n".utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(2)
}
