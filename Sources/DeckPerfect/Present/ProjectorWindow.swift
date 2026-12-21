import AppKit

/// The projection view: a black background over the whole area and the bitmap
/// of the slide inside the fitted rectangle. What is left over are black bars,
/// never a crop: the projected slide stays the one that comes out of the PDF.
///
/// The drawing lives on three layers rather than in a `draw(_:)`, because that
/// is what makes the transitions possible: `slide` holds the slide on screen,
/// `incoming` the one coming in, and `color` is the veil of `fadeThroughColor`.
/// Outside a transition the last two are hidden and the view costs what it did
/// before.
public final class ProjectorView: NSView {
    let slideLayer = CALayer()
    let incomingLayer = CALayer()
    private let colorLayer = CALayer()

    /// The bitmap on screen right now; `nil` when the projection is blacked out.
    public private(set) var image: CGImage?
    /// The pixel size of the last bitmap: it is what recomputes the fitted
    /// rectangle when the window changes screen.
    private var contentSize: CGSize = .zero

    /// Closes the transition under way. It is called at the end of the
    /// animation, but also at once, if the presenter advances again before it
    /// has finished.
    private var pendingFinish: (() -> Void)?
    /// Every transition has its own number: the completion blocks of a
    /// transition overtaken by the next one recognise themselves and do nothing.
    var generation = 0
    /// The temporary layers of the effects in `ProjectorEffects.swift`:
    /// `restingState()` takes them all away.
    var effectLayers: [CALayer] = []

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // `crossZoom` puts a Core Image filter on the slide layers.
        layerUsesCoreImageFilters = true
        guard let root = layer else { return }
        root.backgroundColor = NSColor.black.cgColor
        for sublayer in [slideLayer, incomingLayer, colorLayer] {
            sublayer.contentsGravity = .resize
            sublayer.isOpaque = false
            root.addSublayer(sublayer)
        }
        incomingLayer.isHidden = true
        colorLayer.isHidden = true
        colorLayer.zPosition = 2
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("not constructible from a nib") }

    public override var isOpaque: Bool { true }

    /// The rectangle the slide sits in, with the black bars around it.
    var slideRect: CGRect {
        SlideRasterizer.fittedRect(content: contentSize, in: bounds.size)
    }

    /// A change of screen or resolution puts the layers back in place. A
    /// transition under way is closed first: its frames speak of a geometry that
    /// is no longer there.
    public override func layout() {
        super.layout()
        finishPending()
        withoutImplicitAnimations {
            slideLayer.frame = slideRect
            colorLayer.frame = bounds
        }
    }

    // MARK: - What is on screen

    /// Shows a bitmap, optionally animating its arrival. `nil` blacks the screen
    /// out, always at once: the blackout is a switch, not an effect.
    public func show(_ image: CGImage?, transition: SlideTransition = .none) {
        finishPending()
        generation += 1

        let outgoing = self.image
        self.image = image

        // Nothing to animate: no transition, one of the two ends is the
        // blackout, or the bitmap changed size because the screen did.
        guard transition.isAnimated, let image, let outgoing,
              image.width == outgoing.width, image.height == outgoing.height
        else {
            if let image { contentSize = CGSize(width: image.width, height: image.height) }
            withoutImplicitAnimations {
                slideLayer.frame = slideRect
                slideLayer.contents = image
                slideLayer.opacity = 1
                slideLayer.transform = CATransform3DIdentity
                incomingLayer.isHidden = true
                incomingLayer.contents = nil
                colorLayer.isHidden = true
            }
            return
        }

        contentSize = CGSize(width: image.width, height: image.height)
        switch transition.kind {
        case .fadeThroughColor: fadeThroughColor(to: image, transition: transition)
        case .cube: cube(to: image, transition: transition)
        case .doorway: doorway(to: image, transition: transition)
        case .dots: dots(to: image, transition: transition)
        case .crossZoom: crossZoom(to: image, transition: transition)
        default: slideIn(image, transition: transition)
        }
    }

    // MARK: - The transitions

    /// `fade`, `zoom`, `push` and `reveal`: the new slide comes in on a layer
    /// above (or below, in `reveal`) the old one, and the two move together.
    func slideIn(_ image: CGImage, transition: SlideTransition) {
        let rect = slideRect
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = CGPoint(x: center.x + transition.incomingOffset.dx * rect.width,
                            y: center.y + transition.incomingOffset.dy * rect.height)
        let end = CGPoint(x: center.x + transition.outgoingOffset.dx * rect.width,
                          y: center.y + transition.outgoingOffset.dy * rect.height)
        let fades = transition.kind == .fade || transition.kind == .zoom

        withoutImplicitAnimations {
            incomingLayer.frame = rect
            incomingLayer.position = start
            incomingLayer.contents = image
            incomingLayer.opacity = fades ? 0 : 1
            incomingLayer.transform = transition.kind == .zoom
                ? CATransform3DMakeScale(transition.zoomStartScale, transition.zoomStartScale, 1)
                : CATransform3DIdentity
            // In `reveal` it is the old slide that slides away and uncovers the
            // new one: the incoming slide must sit underneath.
            incomingLayer.zPosition = transition.kind == .reveal ? -1 : 1
            incomingLayer.isHidden = false
        }

        animate(generation: generation, duration: transition.duration) {
            self.animate(self.incomingLayer, "position", from: start, to: center,
                         duration: transition.duration)
            if fades {
                self.animate(self.incomingLayer, "opacity", from: 0, to: 1,
                             duration: transition.duration)
            }
            if transition.kind == .zoom {
                self.animate(self.incomingLayer, "transform",
                             from: CATransform3DMakeScale(transition.zoomStartScale,
                                                          transition.zoomStartScale, 1),
                             to: CATransform3DIdentity, duration: transition.duration)
            }
            if transition.slides {
                self.animate(self.slideLayer, "position", from: center, to: end,
                             duration: transition.duration)
            }
        }
    }

    /// `fadeThroughColor`: the veil rises until it covers everything, the slide
    /// is swapped behind it, and the veil falls. Two halves, not a cross-fade:
    /// that is exactly the point of the effect.
    private func fadeThroughColor(to image: CGImage, transition: SlideTransition) {
        let half = max(transition.duration / 2, 0.01)
        let mark = generation

        withoutImplicitAnimations {
            colorLayer.frame = bounds
            colorLayer.backgroundColor = transition.color.cgColor
            colorLayer.opacity = 0
            colorLayer.isHidden = false
        }

        pendingFinish = { [weak self] in self?.restingState() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == mark else { return }
            // Halfway: behind the opaque veil the slide is swapped unseen.
            self.withoutImplicitAnimations { self.slideLayer.contents = image }
            self.animate(generation: mark, duration: half) {
                self.animate(self.colorLayer, "opacity", from: 1, to: 0, duration: half)
            }
        }
        animate(colorLayer, "opacity", from: 0, to: 1, duration: half)
        CATransaction.commit()
    }

    // MARK: - Mechanics of the animations

    /// Wraps the animations of a transition and schedules its closing.
    func animate(generation mark: Int, duration: Double, _ body: () -> Void) {
        pendingFinish = { [weak self] in self?.restingState() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == mark else { return }
            self.finishPending()
        }
        body()
        CATransaction.commit()
    }

    /// An explicit animation, with the final value already written into the
    /// model: that way the layer stays there at the end, instead of snapping
    /// back to where it started.
    func animate(_ layer: CALayer, _ keyPath: String,
                         from: Any, to: Any, duration: Double) {
        layer.setValue(to, forKeyPath: keyPath)
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.fillMode = .both
        layer.add(animation, forKey: keyPath)
    }

    private func finishPending() {
        guard let block = pendingFinish else { return }
        pendingFinish = nil
        block()
    }

    /// The current slide on its layer, the other two out of the way.
    private func restingState() {
        withoutImplicitAnimations {
            slideLayer.removeAllAnimations()
            incomingLayer.removeAllAnimations()
            colorLayer.removeAllAnimations()
            effectLayers.forEach { $0.removeFromSuperlayer() }
            effectLayers = []
            for layer in [slideLayer, incomingLayer] {
                layer.mask = nil
                layer.filters = nil
            }
            slideLayer.isHidden = false

            slideLayer.frame = slideRect
            slideLayer.contents = image
            slideLayer.opacity = 1
            slideLayer.transform = CATransform3DIdentity

            incomingLayer.isHidden = true
            incomingLayer.contents = nil
            colorLayer.isHidden = true
        }
    }

    /// Without it, every assignment to a layer would animate on its own.
    func withoutImplicitAnimations(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

/// The full-screen window on the projection display: borderless, above the menu
/// bar, as large as the screen. It is not a system full screen (which would
/// require a dedicated space and an app bundle): it is simply a window that
/// covers the display.
final class ProjectorWindow: NSWindow {
    private let projectorView = ProjectorView(frame: .zero)

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless,
                   backing: .buffered, defer: false)
        isOpaque = true
        hasShadow = false
        isReleasedWhenClosed = false
        backgroundColor = .black
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        // It follows the presenter across spaces, and stays out of Exposé.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone]
        contentView = projectorView
        place(on: screen)
    }

    /// A borderless window does not become key on its own, and without a key
    /// window the keystrokes never reach the application.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Puts the window back on a screen, even after a change of topology.
    func place(on screen: NSScreen) {
        setFrame(screen.frame, display: true)
    }

    /// `nil` blacks the screen out.
    func show(_ image: CGImage?, transition: SlideTransition = .none) {
        projectorView.show(image, transition: transition)
    }
}
