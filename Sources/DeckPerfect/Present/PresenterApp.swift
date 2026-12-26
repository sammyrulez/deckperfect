import AppKit

public extension DisplayInfo {
    /// The connected displays, in `NSScreen.screens` order.
    static func current() -> [DisplayInfo] { from(NSScreen.screens) }

    /// Builds the descriptions from a list of screens already read: whoever
    /// opens the windows must index *that same* list, because `DisplaySelection`
    /// holds positions into it.
    internal static func from(_ screens: [NSScreen]) -> [DisplayInfo] {
        let main = NSScreen.main
        return screens.enumerated().map { index, screen in
            DisplayInfo(index: index,
                        name: screen.localizedName,
                        pixelSize: CGSize(width: screen.frame.width * screen.backingScaleFactor,
                                          height: screen.frame.height * screen.backingScaleFactor),
                        isMain: screen == main)
        }
    }
}

public enum PresenterError: Error, CustomStringConvertible {
    case emptyDeck

    public var description: String {
        switch self {
        case .emptyDeck: return "the deck has no slides to present"
        }
    }
}

/// `--present --watch`: the Markdown file to listen to, and how to read the
/// deck again — parsing, theme and fonts, as on the way in.
public struct PresenterReload {
    public let file: URL
    public let read: () throws -> (SlideDeck, StylesheetResolver, ImageLoader)

    public init(file: URL, read: @escaping () throws -> (SlideDeck, StylesheetResolver, ImageLoader)) {
        self.file = file
        self.read = read
    }
}

/// The AppKit application of the projector mode. `run` does not return until the
/// presentation closes: it is only in here that the process turns from a
/// terminal tool into an application with a user interface.
public enum PresenterApp {
    public static func run(deck: SlideDeck, resolver: StylesheetResolver, images: ImageLoader,
                           forceAutoscale: Bool, projectorFlag: Int?, notesFlag: Int?,
                           defaultTransition: SlideTransition = .none,
                           control: Bool = false, reload: PresenterReload? = nil) throws {
        // The screens are read once and kept: `DisplaySelection` indexes this
        // list, not `DisplayInfo.index`.
        let screens = NSScreen.screens
        let selection = try DisplayChoice.resolve(
            displays: DisplayInfo.from(screens),
            projectorFlag: projectorFlag, notesFlag: notesFlag,
            interactive: isatty(STDIN_FILENO) != 0,
            ask: { question in
                FileHandle.standardOutput.write(Data(question.utf8))
                return readLine()
            })

        // An empty deck stops here, before the layout: there is no sense in
        // making anyone wait only to open nothing.
        guard !deck.slides.isEmpty else { throw PresenterError.emptyDeck }

        let rasterizer = prepareRasterizer(deck: deck, resolver: resolver, images: images,
                                           forceAutoscale: forceAutoscale)

        // The clock starts here: `PresentationModel` stamps the time in its
        // `init`, and building it before the layout would start it with the
        // minutes of a long deck already on it.
        guard let model = PresentationModel(deck: deck) else { throw PresenterError.emptyDeck }

        let sheet = resolver.stylesheet(for: SlideAttributes(is4by3: deck.options.aspectRatio.is4by3))
        let presentation = Presentation(deck: deck, model: model, rasterizer: rasterizer,
                                        sheet: sheet, selection: selection,
                                        defaultTransition: defaultTransition,
                                        control: control, forceAutoscale: forceAutoscale)

        let app = NSApplication.shared
        // Without an `.app` bundle this is what gives the executable keyboard focus.
        app.setActivationPolicy(.regular)
        presentation.openWindows(on: screens)
        app.activate(ignoringOtherApps: true)
        presentation.start()
        presentation.watchDatasets(baseURL: images.baseURL)
        if let reload { presentation.watchSource(reload) }
        app.run()
    }

    /// A rasteriser with every slide and build step already laid out — engines
    /// included — because during the talk no advance must ever make anyone
    /// wait. The layout warnings are printed now, on the terminal: once the
    /// windows are open nobody would read them, and fonts and images are only
    /// known after the layout has asked for them.
    fileprivate static func prepareRasterizer(deck: SlideDeck, resolver: StylesheetResolver,
                                              images: ImageLoader,
                                              forceAutoscale: Bool) -> SlideRasterizer {
        let rasterizer = SlideRasterizer(deck: deck, resolver: resolver,
                                         images: images, forceAutoscale: forceAutoscale)
        var overflow: [Int: CGFloat] = [:]
        var autoscaled: Set<Int> = []
        for index in deck.slides.indices {
            for step in 0..<max(deck.slides[index].buildStepCount, 1) {
                let result = rasterizer.layout(slideIndex: index, step: step)
                overflow[index] = max(overflow[index] ?? 0, result.overflow)
                if result.autoscaleEnabled { autoscaled.insert(index) }
            }
        }
        reportWarnings(deck: deck, images: images,
                       overflow: overflow, autoscaled: autoscaled)
        return rasterizer
    }

    /// The same warnings the PDF path collects in `RenderReport`: overflowing
    /// content, substituted fonts, missing images and resources.
    /// There is no report to return here — the function does not come back until
    /// the talk is over — so they are written to `stderr` as the CLI does.
    private static func reportWarnings(deck: SlideDeck, images: ImageLoader,
                                       overflow: [Int: CGFloat], autoscaled: Set<Int>) {
        func warn(_ message: String) {
            FileHandle.standardError.write(Data("warning: \(message)\n".utf8))
        }

        for index in deck.slides.indices.sorted() {
            guard let amount = overflow[index], amount > 1 else { continue }
            // The same wording as the PDF path, including the variant that says
            // autoscale would take care of the overflow.
            let how = autoscaled.contains(index)
                ? " even after autoscale"
                : " (autoscale off)"
            warn("slide \(deck.slides[index].index): the content overflows by"
                 + " \(Int(amount.rounded())) pt\(how)")
        }

        var needsOpenFonts = false
        for resolution in FontResolver.shared.reportResolutions() {
            if resolution.isGenericFallback || resolution.origin == .systemFallback {
                needsOpenFonts = true
            }
            let how = resolution.isGenericFallback
                ? "system font (no known substitute)"
                : "\(resolution.resolved)\(resolution.origin.map { " — \($0.label)" } ?? "")"
            warn("font not installed \(resolution.requested) → \(how)")
        }
        if needsOpenFonts {
            FileHandle.standardError.write(Data(
                "hint: Scripts/fetch-open-fonts.sh --install installs the free substitutes\n".utf8))
        }

        for error in PlotEngine.shared.errors { warn("chart: \(error)") }

        let missing = Array(Set(images.report.missing)).sorted()
        if !missing.isEmpty { warn("images not found: \(missing.joined(separator: ", "))") }
        let unsupported = Array(Set(images.report.unsupported)).sorted()
        if !unsupported.isEmpty {
            warn("unsupported resources: \(unsupported.joined(separator: ", "))")
        }
    }
}

/// Holds model, rasteriser and windows together: it receives the keystrokes,
/// updates what is on screen and governs the memory the bitmaps take.
private final class Presentation {
    private var deck: SlideDeck
    private let model: PresentationModel
    private var rasterizer: SlideRasterizer
    private let forceAutoscale: Bool
    private let sheet: Stylesheet
    private let selection: DisplaySelection
    /// The transition for the slides that declare none, from `--transition`.
    private let defaultTransition: SlideTransition
    /// `--present-control`: commands arrive on stdin and every change of
    /// position is reported on stdout (see `PresentationControl`).
    private let control: Bool
    /// Where the presentation was at the last update: comparing against it is
    /// what says whether there is a transition to play, and in which direction.
    private var shown: PresentationPosition?

    private var projectorWindow: ProjectorWindow?
    private var notesWindow: NotesWindow?
    /// The pixel size of the projection screen: that is what things are
    /// rasterised at.
    private var projectorPixels: CGSize = .zero

    private var keyMonitor: Any?
    /// The linked datasets of the charts, watched for as long as the talk lasts.
    private var datasetWatcher: DatasetWatcher?
    /// `--watch`: the Markdown, read again on every save.
    private var sourceWatcher: DeckWatcher?
    private var screensObserver: NSObjectProtocol?
    private var clockTimer: Timer?

    init(deck: SlideDeck, model: PresentationModel, rasterizer: SlideRasterizer,
         sheet: Stylesheet, selection: DisplaySelection,
         defaultTransition: SlideTransition, control: Bool, forceAutoscale: Bool) {
        self.control = control
        self.forceAutoscale = forceAutoscale
        self.deck = deck
        self.model = model
        self.rasterizer = rasterizer
        self.sheet = sheet
        self.selection = selection
        self.defaultTransition = defaultTransition
    }

    // MARK: - Windows

    func openWindows(on screens: [NSScreen]) {
        guard let projectorScreen = screens[safe: selection.projector] ?? screens.last else { return }
        let projector = ProjectorWindow(screen: projectorScreen)
        projectorWindow = projector
        projectorPixels = pixelSize(of: projectorScreen)

        // With a single display there is no presenter view: `resolve` guarantees
        // it with `notes == nil`, but the screen might be gone all the same.
        if let index = selection.notes, let notesScreen = screens[safe: index],
           notesScreen != projectorScreen {
            let notes = NotesWindow(screen: notesScreen, sheet: sheet)
            notesWindow = notes
            projector.orderFrontRegardless()
            notes.makeKeyAndOrderFront(nil)
        } else {
            projector.makeKeyAndOrderFront(nil)
        }
    }

    func start() {
        // The Dock and the menu bar would disappear under the projection window
        // anyway, but on the presenter screen they would stay in the way.
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let key = Presentation.command(for: event) else { return event }
            self.perform(key)
            return nil
        }

        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in self?.screensChanged() }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        // In `.common` the clock keeps running even while the presenter window
        // is dragged or resized.
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer

        if control { startControlChannel() }
        refresh()
    }

    /// Linked datasets refresh while the deck is on screen: when a file is
    /// edited, replaced, removed or restored, the slides that read it are laid
    /// out again — a removed file shows the diagnostic figure, a restored one
    /// brings the chart back — and the screens are refreshed. The Markdown
    /// itself is reloaded only with `--watch` (see `watchSource`).
    func watchDatasets(baseURL: URL) {
        let slides = PlotDatasets.slidesByDataset(in: deck, baseURL: baseURL)
        guard !slides.isEmpty else { return }
        let watcher = DatasetWatcher(files: Array(slides.keys)) { [weak self] changes in
            guard let self else { return }
            var affected: Set<Int> = []
            for (file, change) in changes {
                affected.formUnion(slides[file] ?? [])
                let what: String
                switch change {
                case .modified: what = "changed"
                case .removed: what = "removed"
                case .restored: what = "restored"
                }
                FileHandle.standardError.write(Data("chart data \(what): \(file.path)\n".utf8))
            }
            self.rasterizer.invalidate(slides: affected)
            self.refresh()
        }
        watcher.start()
        datasetWatcher = watcher
    }

    /// `--watch`: every save of the Markdown reads the deck again. The new
    /// version is laid out in full before it replaces the old one — the same
    /// promise as at the start, no advance waits — and the screens move to it
    /// at the same position, without a transition. A deck that cannot be read,
    /// or that has no slides, leaves the previous version on screen.
    func watchSource(_ reload: PresenterReload) {
        let watcher = DeckWatcher(files: { [reload.file] }) { [weak self] changes in
            guard let self, changes.values.contains(where: { $0 != .removed }) else { return }
            self.reloadDeck(reload)
        }
        watcher.start()
        sourceWatcher = watcher
        FileHandle.standardError.write(Data("watching \(reload.file.path)\n".utf8))
    }

    private func reloadDeck(_ reload: PresenterReload) {
        func say(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }
        let newDeck: SlideDeck, resolver: StylesheetResolver, images: ImageLoader
        do {
            (newDeck, resolver, images) = try reload.read()
        } catch {
            say("warning: cannot reload \(reload.file.lastPathComponent): \(error) — the previous version stays on screen")
            return
        }
        guard !newDeck.slides.isEmpty else {
            say("warning: \(reload.file.lastPathComponent) has no slides — the previous version stays on screen")
            return
        }
        let newRasterizer = PresenterApp.prepareRasterizer(deck: newDeck, resolver: resolver, images: images,
                                                           forceAutoscale: forceAutoscale)
        deck = newDeck
        rasterizer = newRasterizer
        model.replaceDeck(newDeck)
        // The datasets may have changed with the deck.
        datasetWatcher?.stop()
        datasetWatcher = nil
        watchDatasets(baseURL: images.baseURL)
        // Same position: nothing to animate.
        shown = model.position
        refresh()
        say("reloaded \(reload.file.lastPathComponent): \(newDeck.slides.count) slides,"
            + " showing slide \(model.position.slide + 1)")
    }

    // MARK: - Control channel

    /// Reads the commands on a thread of their own — `readLine` blocks — and
    /// applies them on the main thread, where the windows live. The end of
    /// stdin closes the presentation.
    private func startControlChannel() {
        let thread = Thread { [weak self] in
            while let line = readLine() {
                DispatchQueue.main.async { self?.handleControl(line) }
            }
            DispatchQueue.main.async { self?.stop() }
        }
        thread.start()
    }

    private func handleControl(_ line: String) {
        guard let (id, command) = PresentationControl.parse(line) else {
            report("\(line.split(separator: " ").first ?? "-") error unknown command")
            return
        }
        switch command {
        case .quit:
            report("\(id) quit")
            stop()
            return
        case .state:
            break
        case .black:
            model.handle(.black)
            refresh()
        case .navigate(.next):
            model.handle(.forward)
            refresh()
        case .navigate(.previous):
            model.handle(.backward)
            refresh()
        case .navigate(let navigation):
            model.go(to: navigation.apply(to: model.position, in: deck))
            refresh()
        }
        report(PresentationControl.positionLine(id: id, model.position, blacked: model.isBlacked))
    }

    private func report(_ line: String) {
        guard control else { return }
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }

    private func stop() {
        datasetWatcher?.stop()
        datasetWatcher = nil
        sourceWatcher?.stop()
        sourceWatcher = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screensObserver { NotificationCenter.default.removeObserver(screensObserver) }
        screensObserver = nil
        clockTimer?.invalidate()
        clockTimer = nil

        NSApp.presentationOptions = []
        projectorWindow?.orderOut(nil)
        notesWindow?.orderOut(nil)
        projectorWindow = nil
        notesWindow = nil
        NSApp.stop(nil)
        // `stop` takes effect after the next event: from a key press there is
        // one, from the control channel (a dispatched block) there may be none
        // for a while. An empty event makes `run` return at once.
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil,
                                         subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }

    // MARK: - Keyboard

    /// The keys of the presentation. Combinations with ⌘ are left to the system,
    /// or ⌘Q would no longer quit the application.
    static func command(for event: NSEvent) -> PresentationKey? {
        if event.modifierFlags.contains(.command) { return nil }
        switch Int(event.keyCode) {
        case 124, 49: return .forward   // right arrow, space bar
        case 123: return .backward      // left arrow
        case 53: return .quit           // esc
        default: break
        }
        if event.charactersIgnoringModifiers?.lowercased() == "b" { return .black }
        return nil
    }

    private func perform(_ key: PresentationKey) {
        if model.handle(key) {
            refresh()
        } else {
            stop()
        }
    }

    // MARK: - Updating

    private func refresh() {
        let position = model.position
        let current = image(slide: position.slide, step: position.step)
        // The first slide comes from nowhere, and the blackout is a switch: in
        // both cases there is nothing to animate.
        let transition = model.isBlacked
            ? SlideTransition.none
            : shown.map { model.transition(from: $0, fallback: defaultTransition) } ?? .none
        shown = position
        projectorWindow?.show(model.isBlacked ? nil : current, transition: transition)
        report(PresentationControl.positionLine(id: "-", position, blacked: model.isBlacked))

        if let notesWindow {
            // On the last slide `nextSlideIndex` is `nil`: asking the rasteriser
            // for the slide after the last would be an index out of range.
            var state = NotesState(current: current, currentCaption: currentCaption(),
                                   next: nil, nextCaption: "Next slide",
                                   nextPlaceholder: "End of the deck",
                                   notes: model.presenterNotes)
            if let next = model.nextSlideIndex {
                state.next = image(slide: next, step: 0)
                state.nextCaption = "Slide \(next + 1)"
                state.nextPlaceholder = "Preview unavailable"
            }
            notesWindow.update(state)
            notesWindow.updateClock(Presentation.clock(model.elapsed))
        }

        // Sliding window: the current slide and one on each side. The rest of the
        // bitmaps are dropped, the layouts stay.
        let last = deck.slides.count - 1
        rasterizer.dropRaster(outside: max(position.slide - 1, 0)...min(position.slide + 1, last))
    }

    private func tick() {
        notesWindow?.updateClock(Presentation.clock(model.elapsed))
    }

    /// `h:mm:ss`, counting up and never resetting.
    static func clock(_ elapsed: TimeInterval) -> String {
        let total = max(Int(elapsed), 0)
        return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    private func currentCaption() -> String {
        let position = model.position
        var text = "Slide \(position.slide + 1) of \(deck.slides.count)"
        let steps = deck.slides[position.slide].buildStepCount
        if steps > 1 { text += " · step \(position.step + 1) of \(steps)" }
        return text
    }

    /// The bitmap of the slide, rasterised into the rectangle fitted to the
    /// projection screen: the bars stay black and are not rasterised.
    private func image(slide: Int, step: Int) -> CGImage? {
        let content = rasterizer.layout(slideIndex: slide, step: step).size
        let size = SlideRasterizer.fittedRect(content: content, in: projectorPixels).size
        return rasterizer.image(slideIndex: slide, step: step, pixelSize: size)
    }

    private func pixelSize(of screen: NSScreen) -> CGSize {
        CGSize(width: screen.frame.width * screen.backingScaleFactor,
               height: screen.frame.height * screen.backingScaleFactor)
    }

    // MARK: - Change of topology

    /// Projector unplugged, resolution changed, screen asleep: the presentation
    /// does not stop. The windows move to the screens that are left, and the
    /// bitmaps are redone at the new size.
    private func screensChanged() {
        let screens = NSScreen.screens
        guard !screens.isEmpty, let projector = projectorWindow else { return }

        let projectorIndex = min(selection.projector, screens.count - 1)
        let projectorScreen = screens[projectorIndex]
        projector.place(on: projectorScreen)
        projectorPixels = pixelSize(of: projectorScreen)

        if let notesWindow {
            let wanted = min(selection.notes ?? 0, screens.count - 1)
            let index = wanted == projectorIndex
                ? screens.indices.first(where: { $0 != projectorIndex })
                : wanted
            if let index {
                notesWindow.place(on: screens[index])
                notesWindow.orderFront(nil)
            } else {
                // One screen left: the presenter view gets out of the way and the
                // projection carries on alone.
                notesWindow.orderOut(nil)
            }
        }

        refresh()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
