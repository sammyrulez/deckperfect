import Foundation

/// The navigation commands of `navigate_presentation`, the same as Deckset's:
/// `next` and `previous` walk the build steps, the others move by slide.
public enum PresentationNavigation: Equatable {
    case next, previous, nextSlide, previousSlide, first, last
    /// 0-based slide and step.
    case goTo(slide: Int, step: Int)

    /// Where the command leads from `position`, for a presentation that is not
    /// running (the stopped preview the MCP server keeps) and for the jumps of
    /// one that is. `next`/`previous` follow `PresentationModel` exactly.
    public func apply(to position: PresentationPosition, in deck: SlideDeck) -> PresentationPosition {
        guard !deck.slides.isEmpty else { return PresentationPosition(slide: 0, step: 0) }
        let current = PresentationNavigation.clamp(position, in: deck)
        let last = deck.slides.count - 1
        switch self {
        case .next:
            if current.step + 1 < deck.slides[current.slide].buildStepCount {
                return PresentationPosition(slide: current.slide, step: current.step + 1)
            }
            return current.slide < last ? PresentationPosition(slide: current.slide + 1, step: 0) : current
        case .previous:
            if current.step > 0 { return PresentationPosition(slide: current.slide, step: current.step - 1) }
            guard current.slide > 0 else { return current }
            return PresentationPosition(slide: current.slide - 1,
                                        step: deck.slides[current.slide - 1].buildStepCount - 1)
        case .nextSlide:
            return PresentationPosition(slide: min(current.slide + 1, last), step: 0)
        case .previousSlide:
            return PresentationPosition(slide: max(current.slide - 1, 0), step: 0)
        case .first:
            return PresentationPosition(slide: 0, step: 0)
        case .last:
            return PresentationPosition(slide: last, step: 0)
        case .goTo(let slide, let step):
            return PresentationNavigation.clamp(PresentationPosition(slide: slide, step: step), in: deck)
        }
    }

    /// The position brought inside the deck.
    public static func clamp(_ position: PresentationPosition, in deck: SlideDeck) -> PresentationPosition {
        guard !deck.slides.isEmpty else { return PresentationPosition(slide: 0, step: 0) }
        let slide = min(max(position.slide, 0), deck.slides.count - 1)
        let step = min(max(position.step, 0), deck.slides[slide].buildStepCount - 1)
        return PresentationPosition(slide: slide, step: step)
    }
}

/// The control channel of `--present --present-control`: how the MCP server
/// drives a projector running in a child process.
///
/// One command per line on stdin, `<id> <command> [arguments]`:
/// `next`, `previous`, `next_slide`, `previous_slide`, `first`, `last`,
/// `goto <slide> <step>` (0-based), `black`, `state`, `quit`.
/// The projector answers on stdout with `<id> position <slide> <step> <blacked>`
/// after applying a command, and `- position …` after every change made with
/// the keyboard. When stdin closes the presentation ends: the window never
/// outlives the server that opened it.
public enum PresentationControl {
    public enum Command: Equatable {
        case navigate(PresentationNavigation)
        case black, state, quit
    }

    /// Parses a command line; `nil` when it is not one.
    public static func parse(_ line: String) -> (id: String, command: Command)? {
        let words = line.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return nil }
        let id = words[0]
        switch words[1] {
        case "next": return (id, .navigate(.next))
        case "previous": return (id, .navigate(.previous))
        case "next_slide": return (id, .navigate(.nextSlide))
        case "previous_slide": return (id, .navigate(.previousSlide))
        case "first": return (id, .navigate(.first))
        case "last": return (id, .navigate(.last))
        case "goto":
            guard words.count == 4, let slide = Int(words[2]), let step = Int(words[3]) else { return nil }
            return (id, .navigate(.goTo(slide: slide, step: step)))
        case "black": return (id, .black)
        case "state": return (id, .state)
        case "quit": return (id, .quit)
        default: return nil
        }
    }

    /// The line a projector writes to report where it is.
    public static func positionLine(id: String, _ position: PresentationPosition, blacked: Bool) -> String {
        "\(id) position \(position.slide) \(position.step) \(blacked ? 1 : 0)"
    }

    /// Reads a position line back: `(id, position, blacked)`.
    public static func parsePosition(_ line: String) -> (id: String, position: PresentationPosition, blacked: Bool)? {
        let words = line.split(separator: " ").map(String.init)
        guard words.count == 5, words[1] == "position",
              let slide = Int(words[2]), let step = Int(words[3]) else { return nil }
        return (words[0], PresentationPosition(slide: slide, step: step), words[4] == "1")
    }
}
