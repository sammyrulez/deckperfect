import AppKit

/// What the presenter window shows at a given moment. The blackout does not
/// appear here: it only concerns the projector.
struct NotesState {
    var current: CGImage?
    var currentCaption: String
    var next: CGImage?
    var nextCaption: String
    /// The text to show in the next-slide frame when there is no bitmap: on the
    /// last slide it says the deck is over.
    var nextPlaceholder: String
    var notes: [[Inline]]
}

/// The colours of the presenter view. They do not come from the theme: the
/// theme dresses the slides, while the frame around them must stay the same
/// whatever the deck.
private enum NotesPalette {
    static let background = NSColor(calibratedWhite: 0.11, alpha: 1)
    static let pane = NSColor(calibratedWhite: 0.17, alpha: 1)
    static let caption = NSColor(calibratedWhite: 0.62, alpha: 1)
    static let clock = NSColor(calibratedWhite: 0.93, alpha: 1)
}

/// Draws a line of text of the frame (captions, clock, messages).
/// It uses the system font: it is not deck content and does not go through the
/// stylesheet.
private func drawChrome(_ text: String, in rect: CGRect, font: NSFont,
                        color: NSColor, alignment: NSTextAlignment = .left) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    paragraph.lineBreakMode = .byTruncatingTail
    (text as NSString).draw(in: rect, withAttributes: [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: paragraph,
    ])
}

/// The preview of a slide: a caption and, below it, the bitmap fitted into the
/// frame with the same black bars as the projection.
final class SlidePreviewView: NSView {
    var caption = "" {
        didSet { needsDisplay = true }
    }
    var image: CGImage? {
        didSet { needsDisplay = true }
    }
    /// Shown in place of the bitmap when there is none.
    var placeholder = "" {
        didSet { needsDisplay = true }
    }

    private let captionHeight: CGFloat = 20

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let captionRect = CGRect(x: bounds.minX, y: bounds.maxY - captionHeight,
                                 width: bounds.width, height: captionHeight)
        drawChrome(caption, in: captionRect,
                   font: .systemFont(ofSize: 13, weight: .medium), color: NotesPalette.caption)

        let frame = CGRect(x: bounds.minX, y: bounds.minY,
                           width: bounds.width, height: bounds.height - captionHeight - 4)
        guard frame.width > 0, frame.height > 0 else { return }
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(frame)

        guard let image else {
            let line = CGRect(x: frame.minX + 8, y: frame.midY - 10,
                              width: frame.width - 16, height: 20)
            drawChrome(placeholder, in: line, font: .systemFont(ofSize: 15),
                       color: NotesPalette.caption, alignment: .center)
            return
        }
        let content = CGSize(width: image.width, height: image.height)
        var rect = SlideRasterizer.fittedRect(content: content, in: frame.size)
        rect.origin.x += frame.minX
        rect.origin.y += frame.minY
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
    }
}

/// The clock: it counts up from the moment the windows open and never resets.
final class ClockView: NSView {
    var text = "0:00:00" {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let captionRect = CGRect(x: bounds.minX, y: bounds.maxY - 20,
                                 width: bounds.width, height: 20)
        drawChrome("Tempo", in: captionRect,
                   font: .systemFont(ofSize: 13, weight: .medium), color: NotesPalette.caption)

        // Fixed-width digits: the clock must not jiggle every second.
        let size = min(bounds.width / 4.6, (bounds.height - 24) / 1.3)
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(size, 12), weight: .regular)
        let box = CGRect(x: bounds.minX, y: bounds.minY,
                         width: bounds.width, height: bounds.height - 24)
        let lineHeight = font.ascender - font.descender
        let line = CGRect(x: box.minX, y: box.midY - lineHeight / 2,
                          width: box.width, height: lineHeight)
        drawChrome(text, in: line, font: font, color: NotesPalette.clock, alignment: .center)
    }
}

/// The presenter notes, rendered through the same typographic path as the
/// slides (`AttributedBuilder` and the `.presenterNotes` style) and enlarged
/// until they fit the frame: this is the area the presenter reads from afar.
final class NotesPaneView: NSView {
    private let sheet: Stylesheet
    private var block: TextBlock?
    /// The size of the text area `block` was built for.
    private var blockArea: CGSize = .zero

    var notes: [[Inline]] = [] {
        didSet {
            // The steps of one slide do not change the notes: without this check
            // the fitting would be redone on every key press.
            guard oldValue != notes else { return }
            block = nil
            needsDisplay = true
        }
    }

    init(sheet: Stylesheet) {
        self.sheet = sheet
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not constructible from a nib") }

    private let padding: CGFloat = 22

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(sheet.backgroundColor.cgColor)
        ctx.fill(bounds)

        let area = CGSize(width: bounds.width - padding * 2, height: bounds.height - padding * 2)
        guard area.width > 0, area.height > 0 else { return }

        guard !notes.isEmpty else {
            let line = CGRect(x: bounds.minX + padding, y: bounds.midY - 10,
                              width: area.width, height: 20)
            drawChrome("No notes for this slide", in: line,
                       font: .systemFont(ofSize: 15), color: NotesPalette.caption)
            return
        }

        if block == nil || blockArea != area {
            block = fittedBlock(in: area)
            blockArea = area
        }
        block?.draw(in: ctx, topLeft: CGPoint(x: padding, y: padding),
                    canvasHeight: bounds.height)
    }

    /// Tries the scales from the largest to the smallest and keeps the first one
    /// that fits in height. If none fits, the smallest stays and the text
    /// overflows: better a long note clipped than a note nobody can read.
    private func fittedBlock(in area: CGSize) -> TextBlock {
        let minScale: CGFloat = 0.5
        let stride: CGFloat = 0.1
        var scale: CGFloat = 2.6
        var candidate = TextBlock(attributed: attributed(scale: scale), width: area.width)
        while candidate.size.height > area.height, scale - stride >= minScale {
            scale -= stride
            candidate = TextBlock(attributed: attributed(scale: scale), width: area.width)
        }
        return candidate
    }

    /// The same construction as the notes page of the PDF: one deck reads the
    /// same way on the presenter screen and on paper.
    private func attributed(scale: CGFloat) -> NSAttributedString {
        let builder = AttributedBuilder(sheet: sheet, scale: scale)
        let style = sheet.style(.presenterNotes)
        let paragraph = builder.paragraphStyle(for: style.scaled(by: scale))
        let string = NSMutableAttributedString()
        for (index, note) in notes.enumerated() {
            if index > 0 {
                string.append(NSAttributedString(
                    string: "\n", attributes: builder.attributes(for: style, paragraph: paragraph)))
            }
            string.append(builder.build(note, base: .presenterNotes, paragraph: paragraph))
        }
        return string
    }
}

/// The content of the presenter view: current slide, next slide, clock and
/// notes. The notes take the lower part, which is the largest.
final class NotesContentView: NSView {
    let current = SlidePreviewView()
    let next = SlidePreviewView()
    let clock = ClockView()
    let notesPane: NotesPaneView

    init(sheet: Stylesheet) {
        notesPane = NotesPaneView(sheet: sheet)
        super.init(frame: .zero)
        for view in [current, next, clock, notesPane] as [NSView] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not constructible from a nib") }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NotesPalette.background.setFill()
        dirtyRect.fill()
    }

    override func layout() {
        super.layout()
        let margin: CGFloat = 20
        let gap: CGFloat = 14
        let width = max(bounds.width - margin * 2, 1)
        let height = max(bounds.height - margin * 2, 1)

        let topHeight = (height * 0.34).rounded()
        let notesHeight = max(height - topHeight - gap, 1)
        let clockWidth = min(240, (width * 0.22).rounded())
        let previewsWidth = max(width - clockWidth - gap * 2, 2)
        let currentWidth = (previewsWidth * 0.58).rounded()
        let nextWidth = previewsWidth - currentWidth

        let topY = margin + notesHeight + gap
        current.frame = CGRect(x: margin, y: topY, width: currentWidth, height: topHeight)
        next.frame = CGRect(x: current.frame.maxX + gap, y: topY,
                            width: nextWidth, height: topHeight)
        clock.frame = CGRect(x: next.frame.maxX + gap, y: topY,
                             width: clockWidth, height: topHeight)
        notesPane.frame = CGRect(x: margin, y: margin, width: width, height: notesHeight)
    }
}

/// The presenter window, on the notes display. It is an ordinary window: the
/// presenter works beside it, they do not project on it.
final class NotesWindow: NSWindow {
    private let notesContent: NotesContentView

    init(screen: NSScreen, sheet: Stylesheet) {
        notesContent = NotesContentView(sheet: sheet)
        super.init(contentRect: screen.visibleFrame,
                   // No close button: an absent-minded click would take the
                   // presenter view away mid-talk, with no way back.
                   styleMask: [.titled, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = "deckperfect — presenter"
        // The presentation keeps this window alive: closing it with the button
        // must not release it from under whoever holds a reference.
        isReleasedWhenClosed = false
        contentView = notesContent
        place(on: screen)
    }

    /// Puts the window back on a screen, even after a change of topology.
    func place(on screen: NSScreen) {
        setFrame(screen.visibleFrame, display: true)
    }

    func update(_ state: NotesState) {
        notesContent.current.caption = state.currentCaption
        notesContent.current.image = state.current
        notesContent.current.placeholder = "Preview unavailable"
        notesContent.next.caption = state.nextCaption
        notesContent.next.image = state.next
        notesContent.next.placeholder = state.nextPlaceholder
        notesContent.notesPane.notes = state.notes
    }

    func updateClock(_ text: String) {
        notesContent.clock.text = text
    }
}
