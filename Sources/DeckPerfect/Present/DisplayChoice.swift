import Foundation
import CoreGraphics

/// A connected display, described without touching AppKit.
/// `index` is the 0-based position; in the user interface it becomes 1-based.
public struct DisplayInfo: Equatable {
    public var index: Int
    public var name: String
    public var pixelSize: CGSize
    public var isMain: Bool

    public init(index: Int, name: String, pixelSize: CGSize, isMain: Bool) {
        self.index = index
        self.name = name
        self.pixelSize = pixelSize
        self.isMain = isMain
    }
}

public enum DisplayChoiceError: Error, CustomStringConvertible {
    case noDisplays
    /// The 1-based index the user typed.
    case indexOutOfRange(Int)
    /// Text typed at the prompt that is not a number, after the allowed attempts.
    case invalidAnswer(String)
    /// The 0-based position of the display that was chosen twice.
    case sameDisplay(Int)

    public var description: String {
        switch self {
        case .noDisplays:
            return "No display available"
        case .indexOutOfRange(let n):
            return "Display \(n) does not exist"
        case .invalidAnswer(let text):
            return "«\(text)» is not a display number"
        case .sameDisplay(let i):
            return "Projection and notes cannot both sit on display \(i + 1)"
        }
    }
}

/// The chosen displays, as 0-based positions in the list handed to `resolve`.
public struct DisplaySelection: Equatable {
    public var projector: Int
    public var notes: Int?

    public init(projector: Int, notes: Int?) {
        self.projector = projector
        self.notes = notes
    }
}

public enum DisplayChoice {
    /// Decides where to project and where to show the notes, before opening any
    /// window. `projectorFlag` and `notesFlag` are 1-based indices, as the user
    /// types them. `ask` shows the text it receives and returns the answer;
    /// `nil` or empty accepts the default. The first question includes the menu
    /// of displays.
    public static func resolve(displays: [DisplayInfo], projectorFlag: Int?, notesFlag: Int?,
                               interactive: Bool, ask: (String) -> String?) throws -> DisplaySelection {
        guard !displays.isEmpty else { throw DisplayChoiceError.noDisplays }

        // The flags are always validated: a wrong one must not pass in silence.
        var projector = try position(of: projectorFlag, count: displays.count)
        var notes = try position(of: notesFlag, count: displays.count)

        // With a single display there is nothing to choose and no notes window.
        if displays.count == 1 { return DisplaySelection(projector: 0, notes: nil) }

        if interactive {
            var header = menu(for: displays) + "\n"
            if projector == nil {
                let fallback = defaultProjector(displays, avoiding: notes)
                projector = try answer(question: header + "Display for the projection [\(fallback + 1)]: ",
                                       ask: ask, count: displays.count) ?? fallback
                header = ""
            }
            if notes == nil {
                let fallback = defaultNotes(displays, avoiding: projector!)
                // Picking the projection display at the prompt is a typo like any
                // other: it is asked again, the command does not close.
                notes = try answer(question: header + "Display for the notes [\(fallback + 1)]: ",
                                   ask: ask, count: displays.count,
                                   excluding: projector!) ?? fallback
            }
        }

        // What is missing (with no terminal): projection on the first non-main
        // display, notes on the main one.
        let finalProjector = projector ?? defaultProjector(displays, avoiding: notes)
        let finalNotes = notes ?? defaultNotes(displays, avoiding: finalProjector)
        if finalProjector == finalNotes { throw DisplayChoiceError.sameDisplay(finalProjector) }
        return DisplaySelection(projector: finalProjector, notes: finalNotes)
    }

    /// The list of displays as the user sees it, with 1-based indices.
    public static func menu(for displays: [DisplayInfo]) -> String {
        var lines = ["Available displays:"]
        for (position, display) in displays.enumerated() {
            let size = "\(Int(display.pixelSize.width))x\(Int(display.pixelSize.height))"
            let main = display.isMain ? " (main)" : ""
            lines.append("  \(position + 1)) \(display.name) - \(size)\(main)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Details

    /// Converts a 1-based index into a position, checking the range.
    private static func position(of oneBased: Int?, count: Int) throws -> Int? {
        guard let n = oneBased else { return nil }
        guard (1...count).contains(n) else { throw DisplayChoiceError.indexOutOfRange(n) }
        return n - 1
    }

    /// An empty or absent answer accepts the default (`nil`). Non-numeric text, a
    /// number out of range, or the display already taken by `excluding` are asked
    /// again, up to `maxAttempts` times in all: a typo minutes before the talk
    /// must not close the command. At the end it throws the error of the last
    /// attempt.
    ///
    /// So that a wrong answer is understandable, the reason for the refusal
    /// precedes the next question, going through the same `ask` closure:
    /// `resolve` stays pure and testable with an injected `ask`, without writing
    /// to `stderr` behind anyone's back.
    private static func answer(question: String, ask: (String) -> String?, count: Int,
                               excluding taken: Int? = nil) throws -> Int? {
        let maxAttempts = 3
        var lastError: DisplayChoiceError = .invalidAnswer("")
        var prompt = question
        for attempt in 0..<maxAttempts {
            if attempt > 0 { prompt = lastError.description + "\n" + question }
            let trimmed = ask(prompt)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty { return nil }
            guard let n = Int(trimmed) else {
                lastError = .invalidAnswer(trimmed)
                continue
            }
            guard (1...count).contains(n) else {
                lastError = .indexOutOfRange(n)
                continue
            }
            if n - 1 == taken {
                lastError = .sameDisplay(n - 1)
                continue
            }
            return n - 1
        }
        throw lastError
    }

    private static func defaultProjector(_ displays: [DisplayInfo], avoiding other: Int?) -> Int {
        let candidates = displays.indices.filter { $0 != other }
        return candidates.first(where: { !displays[$0].isMain }) ?? candidates.first ?? 0
    }

    private static func defaultNotes(_ displays: [DisplayInfo], avoiding other: Int) -> Int {
        let candidates = displays.indices.filter { $0 != other }
        return candidates.first(where: { displays[$0].isMain }) ?? candidates.first ?? 0
    }
}
