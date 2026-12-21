import AppKit

/// Where the selection stands in a grid whose rows may differ in length (one
/// row per theme, one cell per variant), and how the arrow keys move it.
public struct ThemeGridSelection: Equatable {
    public enum Direction { case up, down, left, right }

    public let rowLengths: [Int]
    public private(set) var row: Int
    public private(set) var column: Int

    public init(rowLengths: [Int], row: Int, column: Int) {
        self.rowLengths = rowLengths
        self.row = min(max(row, 0), max(rowLengths.count - 1, 0))
        self.column = 0
        self.column = clamped(column)
    }

    public mutating func move(_ direction: Direction) {
        switch direction {
        case .up: row = max(row - 1, 0)
        case .down: row = min(row + 1, max(rowLengths.count - 1, 0))
        case .left: column -= 1
        case .right: column += 1
        }
        column = clamped(column)
    }

    public mutating func select(row: Int, column: Int) {
        guard rowLengths.indices.contains(row), (0..<rowLengths[row]).contains(column) else { return }
        self.row = row
        self.column = column
    }

    private func clamped(_ column: Int) -> Int {
        guard rowLengths.indices.contains(row) else { return 0 }
        return min(max(column, 0), max(rowLengths[row] - 1, 0))
    }
}

/// The window of `--choose-theme`: the deck in every bundled theme and
/// variant on the left, the selection large on the right. `run` does not
/// return until the window closes; like the projector mode, the process is a
/// GUI application only for that long.
public enum ThemePickerApp {
    public enum Outcome: Equatable {
        case chosen(name: String, variant: Int)
        case cancelled
    }

    public enum Failure: Error, CustomStringConvertible {
        case emptyDeck
        public var description: String { "the deck has no slides" }
    }

    public static func run(deck: SlideDeck, images: ImageLoader, samples: [Int]) throws -> Outcome {
        guard !deck.slides.isEmpty, !samples.isEmpty else { throw Failure.emptyDeck }
        let app = NSApplication.shared
        // Without an `.app` bundle this is what gives the executable keyboard focus.
        app.setActivationPolicy(.regular)
        let controller = ThemePickerController(deck: deck, images: images, samples: samples)
        app.mainMenu = mainMenu(cancelTarget: controller,
                                cancelAction: #selector(ThemePickerController.cancelPressed))
        controller.open()
        app.activate(ignoringOtherApps: true)
        app.run()
        return controller.outcome
    }

    /// The menu bar while the window is open. ⌘Q and ⌘W leave like Cancel:
    /// `terminate` would end the process before the command line could say
    /// that nothing was written.
    public static func mainMenu(cancelTarget: AnyObject, cancelAction: Selector) -> NSMenu {
        func item(_ title: String, _ key: String) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: cancelAction, keyEquivalent: key)
            item.target = cancelTarget
            return item
        }
        let appMenu = NSMenu()
        appMenu.addItem(item("Quit Theme Picker", "q"))
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(item("Close", "w"))

        let menu = NSMenu()
        for submenu in [appMenu, fileMenu] {
            let holder = NSMenuItem()
            holder.submenu = submenu
            menu.addItem(holder)
        }
        return menu
    }
}

// MARK: - Controller

private enum PickerPalette {
    static let background = NSColor(calibratedWhite: 0.13, alpha: 1)
    static let pane = NSColor(calibratedWhite: 0.18, alpha: 1)
    static let text = NSColor(calibratedWhite: 0.92, alpha: 1)
    static let caption = NSColor(calibratedWhite: 0.62, alpha: 1)
    static let accent = NSColor.controlAccentColor
    static let warning = NSColor.systemOrange
}

private func drawText(_ text: String, in rect: CGRect, font: NSFont, color: NSColor,
                      alignment: NSTextAlignment = .left) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineBreakMode = .byTruncatingTail
    (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color,
                                                        .paragraphStyle: paragraph])
}

private final class ThemePickerController: NSObject, NSWindowDelegate {
    let deck: SlideDeck
    let samples: [Int]
    let themes = ThemeChoice.bundled()
    let renderer: ThemePreviewRenderer
    /// The theme and variant the deck has today: preselected and outlined.
    let current: (row: Int, column: Int)?
    var selection: ThemeGridSelection
    private(set) var outcome = ThemePickerApp.Outcome.cancelled

    private var window: NSWindow?
    private var grid: ThemeGridView?
    private var detail: SelectionDetailView?
    private var useButton: NSButton?
    private var keyMonitor: Any?
    /// Thumbnails still to draw, rendered one per turn of the run loop so the
    /// window shows at once and fills in.
    private var pending: [(row: Int, column: Int)] = []

    static let thumbnailWidth: CGFloat = 168

    init(deck: SlideDeck, images: ImageLoader, samples: [Int]) {
        self.deck = deck
        self.samples = samples
        self.renderer = ThemePreviewRenderer(deck: deck, images: images)
        let themes = self.themes
        let row = deck.options.themeName.flatMap(BuiltInThemes.canonicalName)
            .flatMap { BuiltInThemes.names.firstIndex(of: $0) }
        let current = row.map { row in
            (row, min(max((deck.options.themeVariant ?? 1) - 1, 0), themes[row].document.variants.count - 1))
        }
        self.current = current
        self.selection = ThemeGridSelection(rowLengths: themes.map(\.document.variants.count),
                                            row: current?.0 ?? 0, column: current?.1 ?? 0)
    }

    var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }
    /// Thumbnails are rendered once at 2x whatever the screen: the window may
    /// move to a display of another scale, and the cache must still find them.
    static let thumbnailPixels = Int(thumbnailWidth * 2)

    func thumbnail(row: Int, column: Int) -> CGImage? {
        renderer.image(themes[row], variantIndex: column, slideIndex: samples[0], pixelWidth: Self.thumbnailPixels)
    }

    func open() {
        // As large as it is useful, never larger than the screen it opens on.
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(1360, screen.width - 40), height: min(820, screen.height - 40))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Choose a theme"
        window.minSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.delegate = self
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = PickerPalette.background.cgColor
        window.contentView = content

        let grid = ThemeGridView(controller: self)
        let scroll = NSScrollView()
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let detail = SelectionDetailView(controller: self)
        detail.translatesAutoresizingMaskIntoConstraints = false

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPressed))
        cancel.keyEquivalent = "\u{1b}"
        let use = NSButton(title: "", target: self, action: #selector(usePressed))
        use.keyEquivalent = "\r"
        use.bezelColor = PickerPalette.accent
        for button in [cancel, use] {
            button.bezelStyle = .rounded
            button.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(button)
        }
        content.addSubview(scroll)
        content.addSubview(detail)

        let gridWidth = ThemeGridView.width(columns: themes.map(\.document.variants.count).max() ?? 1)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: use.topAnchor, constant: -14),
            // The selection pane keeps a useful width; on a narrow screen the
            // grid gives way and scrolls sideways instead.
            scroll.widthAnchor.constraint(lessThanOrEqualToConstant: gridWidth + 16),
            detail.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
            detail.leadingAnchor.constraint(equalTo: scroll.trailingAnchor),
            detail.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            detail.topAnchor.constraint(equalTo: content.topAnchor),
            detail.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            use.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            use.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            cancel.trailingAnchor.constraint(equalTo: use.leadingAnchor, constant: -10),
            cancel.bottomAnchor.constraint(equalTo: use.bottomAnchor),
        ])
        let preferred = scroll.widthAnchor.constraint(equalToConstant: gridWidth + 16)
        preferred.priority = .defaultHigh
        preferred.isActive = true
        grid.frame = NSRect(x: 0, y: 0, width: gridWidth, height: grid.contentHeight)

        self.window = window
        self.grid = grid
        self.detail = detail
        self.useButton = use
        selectionChanged()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !event.modifierFlags.contains(.command) else { return event }
            switch Int(event.keyCode) {
            case 123: self.move(.left)
            case 124: self.move(.right)
            case 125: self.move(.down)
            case 126: self.move(.up)
            default: return event
            }
            return nil
        }

        window.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                               width: size.width, height: size.height), display: false)
        window.makeKeyAndOrderFront(nil)
        pending = themes.indices.flatMap { row in themes[row].document.variants.indices.map { (row, $0) } }
        renderNext()
    }

    /// Renders one thumbnail and schedules the next: the run loop keeps
    /// turning in between, so the window answers while it fills.
    private func renderNext() {
        guard !pending.isEmpty, window != nil else { return }
        let spot = pending.removeFirst()
        _ = thumbnail(row: spot.row, column: spot.column)
        grid?.needsDisplay = true
        DispatchQueue.main.async { [weak self] in self?.renderNext() }
    }

    func move(_ direction: ThemeGridSelection.Direction) {
        selection.move(direction)
        selectionChanged()
    }

    func select(row: Int, column: Int) {
        selection.select(row: row, column: column)
        selectionChanged()
    }

    private func selectionChanged() {
        useButton?.title = "Use \(themes[selection.row].label(variant: selection.column + 1))"
        grid?.needsDisplay = true
        grid?.scrollToSelection()
        detail?.needsDisplay = true
    }

    @objc func usePressed() { choose() }
    @objc func cancelPressed() { close() }

    func choose() {
        outcome = .chosen(name: themes[selection.row].directiveName, variant: selection.column + 1)
        close()
    }

    private func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        pending.removeAll()
        window?.delegate = nil
        window?.orderOut(nil)
        window = nil
        NSApp.stop(nil)
        // `stop` takes effect after the next event: an empty one makes `run`
        // return at once.
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil,
                                         subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }

    func windowWillClose(_ notification: Notification) { close() }
}

// MARK: - The grid

/// One row per theme, its name on the left and one thumbnail per variant.
private final class ThemeGridView: NSView {
    unowned let controller: ThemePickerController

    static let margin: CGFloat = 20
    static let nameWidth: CGFloat = 86
    static let gap: CGFloat = 14
    static let labelHeight: CGFloat = 20

    static func width(columns: Int) -> CGFloat {
        2 * margin + nameWidth + CGFloat(columns) * (ThemePickerController.thumbnailWidth + gap) - gap
    }

    init(controller: ThemePickerController) {
        self.controller = controller
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    var thumbnailHeight: CGFloat { (ThemePickerController.thumbnailWidth * controller.renderer.aspect).rounded() }
    var rowHeight: CGFloat { thumbnailHeight + Self.labelHeight + Self.gap }
    var contentHeight: CGFloat { 2 * Self.margin + CGFloat(controller.themes.count) * rowHeight - Self.gap }

    func cellFrame(row: Int, column: Int) -> CGRect {
        CGRect(x: Self.margin + Self.nameWidth + CGFloat(column) * (ThemePickerController.thumbnailWidth + Self.gap),
               y: Self.margin + CGFloat(row) * rowHeight,
               width: ThemePickerController.thumbnailWidth, height: thumbnailHeight)
    }

    func scrollToSelection() {
        let selection = controller.selection
        scrollToVisible(cellFrame(row: selection.row, column: selection.column).insetBy(dx: -8, dy: -12))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        PickerPalette.background.setFill()
        dirtyRect.fill()
        for (row, theme) in controller.themes.enumerated() {
            let top = Self.margin + CGFloat(row) * rowHeight
            drawText(theme.directiveName,
                     in: CGRect(x: Self.margin, y: top + thumbnailHeight / 2 - 10, width: Self.nameWidth - 8, height: 20),
                     font: .systemFont(ofSize: 14, weight: .semibold), color: PickerPalette.text)
            for column in theme.document.variants.indices {
                let frame = cellFrame(row: row, column: column)
                guard frame.insetBy(dx: -6, dy: -6).intersects(dirtyRect) else { continue }
                // Only what is already rendered: the controller fills the rest in.
                if let image = controller.renderer.cachedImage(theme, variantIndex: column,
                                                                slideIndex: controller.samples[0],
                                                                pixelWidth: ThemePickerController.thumbnailPixels) {
                    ctx.saveGState()
                    // The view is flipped, the bitmap is not.
                    ctx.translateBy(x: frame.minX, y: frame.maxY)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(image, in: CGRect(origin: .zero, size: frame.size))
                    ctx.restoreGState()
                } else {
                    PickerPalette.pane.setFill()
                    frame.fill()
                }
                let selected = controller.selection.row == row && controller.selection.column == column
                let isCurrent = controller.current.map { $0.row == row && $0.column == column } ?? false
                if selected {
                    PickerPalette.accent.setStroke()
                    let path = NSBezierPath(roundedRect: frame.insetBy(dx: -3, dy: -3), xRadius: 4, yRadius: 4)
                    path.lineWidth = 3
                    path.stroke()
                }
                let label = theme.label(variant: column + 1) + (isCurrent ? " · current" : "")
                drawText(label, in: CGRect(x: frame.minX, y: frame.maxY + 3, width: frame.width, height: 16),
                         font: .systemFont(ofSize: 11, weight: selected ? .semibold : .regular),
                         color: selected ? PickerPalette.text : PickerPalette.caption)
            }
        }
    }

    private func hit(_ event: NSEvent) -> (row: Int, column: Int)? {
        let point = convert(event.locationInWindow, from: nil)
        for (row, theme) in controller.themes.enumerated() {
            for column in theme.document.variants.indices
            where cellFrame(row: row, column: column).insetBy(dx: -4, dy: -4).contains(point) {
                return (row, column)
            }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let spot = hit(event) else { return }
        controller.select(row: spot.row, column: spot.column)
        if event.clickCount >= 2 { controller.choose() }
    }
}

// MARK: - The selection

/// The selected theme and variant on every sample slide, with its warnings.
private final class SelectionDetailView: NSView {
    unowned let controller: ThemePickerController

    init(controller: ThemePickerController) {
        self.controller = controller
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    // Layer-backed views do not redraw on resize unless told to.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        PickerPalette.pane.setFill()
        bounds.fill()

        let selection = controller.selection
        let theme = controller.themes[selection.row]
        let inset: CGFloat = 20
        var y: CGFloat = inset
        drawText(theme.label(variant: selection.column + 1),
                 in: CGRect(x: inset, y: y, width: bounds.width - 2 * inset, height: 26),
                 font: .systemFont(ofSize: 20, weight: .bold), color: PickerPalette.text)
        let variantName = theme.document.variants[selection.column].name
        drawText("variant «\(variantName)» · writes theme: \(theme.directiveName), \(selection.column + 1)",
                 in: CGRect(x: inset, y: y + 28, width: bounds.width - 2 * inset, height: 18),
                 font: .systemFont(ofSize: 12), color: PickerPalette.caption)
        y += 58

        let aspect = controller.renderer.aspect
        let width = bounds.width - 2 * inset
        let rest = Array(controller.samples.dropFirst())
        let smallWidth = rest.isEmpty ? 0 : (width - 12 * CGFloat(rest.count - 1)) / CGFloat(rest.count)
        // The large slide shrinks when the pane is short, so the others still fit.
        let available = bounds.height - y - inset - 60 - (rest.isEmpty ? 0 : smallWidth * aspect + 12)
        let bigWidth = min(width, max(available / aspect, 120))

        func draw(slide: Int, in frame: CGRect) {
            // Rendered at a few fixed widths: a live resize would otherwise
            // rasterise, and cache, a new bitmap at every frame.
            let pixels = (Int(frame.width * controller.scale) + 199) / 200 * 200
            guard let image = controller.renderer.image(theme, variantIndex: selection.column, slideIndex: slide,
                                                        pixelWidth: pixels) else { return }
            ctx.saveGState()
            ctx.translateBy(x: frame.minX, y: frame.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(origin: .zero, size: frame.size))
            ctx.restoreGState()
        }

        draw(slide: controller.samples[0], in: CGRect(x: inset, y: y, width: bigWidth, height: bigWidth * aspect))
        y += bigWidth * aspect + 12
        for (index, slide) in rest.enumerated() {
            draw(slide: slide, in: CGRect(x: inset + CGFloat(index) * (smallWidth + 12), y: y,
                                          width: smallWidth, height: smallWidth * aspect))
        }
        if !rest.isEmpty { y += smallWidth * aspect + 12 }

        let notes = controller.renderer.warnings(theme, variantIndex: selection.column)
        for note in notes.prefix(3) {
            drawText("⚠︎ " + note, in: CGRect(x: inset, y: y, width: width, height: 16),
                     font: .systemFont(ofSize: 11), color: PickerPalette.warning)
            y += 18
        }
    }
}
