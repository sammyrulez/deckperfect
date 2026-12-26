import Foundation

/// The commands the presentation understands, already detached from the keys.
public enum PresentationKey {
    case forward, backward, black, quit
}

/// Where the presentation is: the 0-based slide index and the build step.
public struct PresentationPosition: Equatable {
    public var slide: Int
    public var step: Int

    public init(slide: Int, step: Int) {
        self.slide = slide
        self.step = step
    }
}

/// The navigation state of the presentation, with nothing graphical in it.
public final class PresentationModel {
    private var deck: SlideDeck
    private let start = Date()

    public private(set) var position = PresentationPosition(slide: 0, step: 0)
    /// The blackout only concerns the projection: only its state is recorded here.
    public private(set) var isBlacked = false

    /// `nil` when the deck has no slides.
    public init?(deck: SlideDeck) {
        guard !deck.slides.isEmpty else { return nil }
        self.deck = deck
    }

    /// `--watch`: the deck was edited and read again. The clock and the
    /// blackout carry on; the position stays where it was, clamped to the new
    /// deck — a slide that is gone moves the presentation to the last one.
    /// Returns `false`, changing nothing, when the new deck has no slides.
    @discardableResult
    public func replaceDeck(_ newDeck: SlideDeck) -> Bool {
        guard !newDeck.slides.isEmpty else { return false }
        deck = newDeck
        position = PresentationNavigation.clamp(position, in: newDeck)
        return true
    }

    /// Time since the model was created; it never resets.
    public var elapsed: TimeInterval { Date().timeIntervalSince(start) }

    /// The presenter notes of the current slide.
    public var presenterNotes: [[Inline]] { deck.slides[position.slide].presenterNotes }

    /// The slide after the current one, `nil` on the last.
    public var nextSlideIndex: Int? {
        position.slide + 1 < deck.slides.count ? position.slide + 1 : nil
    }

    /// The transition to play to reach the current position starting from
    /// `previous`, with `fallback` for the slides that declare none.
    ///
    /// The rules: nothing animates between the steps of one slide —
    /// `slide-transition` is the transition *between slides*, and the steps have
    /// their own, separate one, which does not exist here. Moving forward, the
    /// transition of the arriving slide applies; moving back, the one of the
    /// slide being left, reversed: that way the return is the exact inverse of
    /// the way out. The forward-only effects (`doorway`, `cube`, `crossZoom`,
    /// `dots`) are the exception: they play only advancing by exactly one
    /// slide, and any other move changes the slide without effect.
    public func transition(from previous: PresentationPosition,
                           fallback: SlideTransition) -> SlideTransition {
        guard previous.slide != position.slide else { return .none }
        let forward = position.slide > previous.slide
        let source = forward ? position.slide : previous.slide
        let declared = deck.slides[source].options.slideTransition ?? fallback
        if declared.forwardOnly && position.slide != previous.slide + 1 { return .none }
        return forward ? declared : declared.reversed
    }

    /// Applies a command. Returns `false` when the presentation must close.
    @discardableResult
    public func handle(_ key: PresentationKey) -> Bool {
        switch key {
        case .quit:
            return false
        case .black:
            isBlacked.toggle()
        case .forward:
            if isBlacked { isBlacked = false } else { advance() }
        case .backward:
            if isBlacked { isBlacked = false } else { retreat() }
        }
        return true
    }

    /// Jumps to a position, clamped to the deck: what the MCP server's
    /// `navigate_presentation` asks the projector for. A jump also lifts the
    /// blackout, as the arrows do.
    public func go(to target: PresentationPosition) {
        isBlacked = false
        position = PresentationNavigation.clamp(target, in: deck)
    }

    private func advance() {
        if position.step + 1 < deck.slides[position.slide].buildStepCount {
            position.step += 1
        } else if let next = nextSlideIndex {
            position = PresentationPosition(slide: next, step: 0)
        }
    }

    private func retreat() {
        if position.step > 0 {
            position.step -= 1
        } else if position.slide > 0 {
            let previous = position.slide - 1
            position = PresentationPosition(slide: previous,
                                            step: deck.slides[previous].buildStepCount - 1)
        }
    }
}
