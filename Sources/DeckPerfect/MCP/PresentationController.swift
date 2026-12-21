import Foundation

/// Runs the projector mode for the MCP server, in a child process.
///
/// The child is `deckperfect <deck> --present --present-control` with the
/// theme the server resolved: exactly what a person would type, so what is
/// projected is what the command line shows. Commands go down its stdin, its
/// positions come back on its stdout (see `PresentationControl`); its stderr
/// is forwarded to the server's, which is the client's log.
///
/// Why not AppKit inside the server: the projector owns the main run loop
/// until the talk ends, and the server needs the main thread for the WebKit
/// engines. In a child, `esc` simply ends the process, a crash in the window
/// code cannot take the connection down, and closing the pipe — the server
/// going away — closes the presentation.
final class PresentationController {
    final class Session {
        let documentID: UUID
        let process: Process
        fileprivate let input: FileHandle
        private let lock = NSLock()
        private var buffer = Data()
        private var answers: [String: (PresentationPosition, Bool)] = [:]
        private var latest: (PresentationPosition, Bool)?
        private var errorTail: [String] = []
        private var nextID = 1

        init(documentID: UUID, process: Process, input: FileHandle) {
            self.documentID = documentID
            self.process = process
            self.input = input
        }

        var isRunning: Bool { process.isRunning }

        /// The last position the projector reported, keyboard included.
        var position: (position: PresentationPosition, blacked: Bool)? {
            lock.lock(); defer { lock.unlock() }
            return latest
        }

        var recentErrors: String {
            lock.lock(); defer { lock.unlock() }
            return errorTail.joined(separator: "\n")
        }

        fileprivate func receive(_ data: Data) {
            lock.lock(); defer { lock.unlock() }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...newline)
                guard let parsed = PresentationControl.parsePosition(line) else { continue }
                latest = (parsed.position, parsed.blacked)
                if parsed.id != "-" { answers[parsed.id] = (parsed.position, parsed.blacked) }
            }
        }

        fileprivate func receiveError(_ data: Data) {
            FileHandle.standardError.write(data)
            let text = String(decoding: data, as: UTF8.self)
            lock.lock(); defer { lock.unlock() }
            errorTail += text.split(separator: "\n").map(String.init)
            if errorTail.count > 20 { errorTail.removeFirst(errorTail.count - 20) }
        }

        fileprivate func makeID() -> String {
            lock.lock(); defer { lock.unlock() }
            nextID += 1
            return String(nextID)
        }

        fileprivate func answer(_ id: String) -> (PresentationPosition, Bool)? {
            lock.lock(); defer { lock.unlock() }
            return answers.removeValue(forKey: id)
        }

        /// Waits for a condition while the child is alive, polling: the pipes
        /// are read on a background queue, the main thread only waits.
        fileprivate func wait(_ timeout: TimeInterval, until condition: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if condition() { return true }
                if !process.isRunning { return condition() }
                usleep(10_000)
            }
            return condition()
        }

        /// Writes a line to the child. The throwing variant: a child that just
        /// died must be an error, not an Objective-C exception (SIGPIPE itself
        /// is ignored by the server).
        fileprivate func write(_ line: String) throws {
            do {
                try input.write(contentsOf: Data((line + "\n").utf8))
            } catch {
                throw ToolError("NOT_PRESENTING", "the presentation is no longer running")
            }
        }

        /// Sends a command and returns the position it led to.
        func send(_ command: String) throws -> (position: PresentationPosition, blacked: Bool) {
            guard isRunning else {
                throw ToolError("NOT_PRESENTING", "the presentation is no longer running")
            }
            let id = makeID()
            try write("\(id) \(command)")
            var result: (PresentationPosition, Bool)?
            guard wait(10, until: { result = answer(id); return result != nil }), let result else {
                throw ToolError("PRESENTATION_UNRESPONSIVE", "the projector did not answer «\(command)»")
            }
            return result
        }
    }

    private(set) var sessions: [UUID: Session] = [:]
    let executableURL: URL?

    init(executableURL: URL?) {
        self.executableURL = executableURL
    }

    /// The running session of a document, forgetting the ones that ended
    /// (`esc` in the projector ends the process).
    func session(for documentID: UUID) -> Session? {
        guard let session = sessions[documentID] else { return nil }
        if !session.isRunning { sessions[documentID] = nil; return nil }
        return session
    }

    /// The running sessions, the ended ones dropped.
    var running: [Session] {
        for (id, session) in sessions where !session.isRunning { sessions[id] = nil }
        return Array(sessions.values)
    }

    /// Starts the projector and waits until it shows its first slide.
    func start(document: OpenDocument, context: DeckContext,
               projectorDisplay: Int?, notesDisplay: Int?) throws -> Session {
        guard let executableURL else {
            throw ToolError("PRESENTATION_UNAVAILABLE", "this server was started without an executable to run"
                            + " the projector with")
        }
        if let other = running.first {
            throw ToolError("ALREADY_PRESENTING", other.documentID == document.id
                            ? "this document is already being presented"
                            : "another document is being presented: stop it before starting another")
        }
        guard !document.deck.slides.isEmpty else {
            throw ToolError("EMPTY_DOCUMENT", "the deck has no slides to present")
        }

        var arguments = [document.url.path, "--present", "--present-control"]
        // The theme the server resolved, passed explicitly: a library theme is
        // not something the command line knows how to find.
        if let url = context.theme.url {
            arguments += ["--theme-file", url.path]
        } else {
            arguments += ["--theme", context.theme.id]
        }
        arguments += ["--variant", String(context.variantIndex + 1)]
        if let projectorDisplay { arguments += ["--projector-display", String(projectorDisplay)] }
        if let notesDisplay { arguments += ["--notes-display", String(notesDisplay)] }
        if let engines = EngineResources.overrideDirectory { arguments += ["--engines", engines.path] }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = document.url.deletingLastPathComponent()
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        let session = Session(documentID: document.id, process: process,
                              input: stdin.fileHandleForWriting)
        stdout.fileHandleForReading.readabilityHandler = { [weak session] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { session?.receive(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak session] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { session?.receiveError(data) }
        }
        do {
            try process.run()
        } catch {
            throw ToolError("PRESENTATION_FAILED", "cannot start \(executableURL.path): \(error)")
        }

        // Everything is laid out before the windows open: a long deck with
        // diagrams takes a while.
        guard session.wait(120, until: { session.position != nil }) else {
            if process.isRunning { process.terminate() }
            let detail = session.recentErrors
            throw ToolError("PRESENTATION_FAILED", "the projector did not start"
                            + (detail.isEmpty ? "" : ": \(detail)"))
        }
        sessions[document.id] = session
        if document.preview != PresentationPosition(slide: 0, step: 0) {
            _ = try? session.send("goto \(document.preview.slide) \(document.preview.step)")
        }
        return session
    }

    /// Stops the presentation of a document. Returns whether one was running.
    @discardableResult
    func stop(documentID: UUID) -> Bool {
        guard let session = session(for: documentID) else { return false }
        sessions[documentID] = nil
        // `quit` is not answered with a position: write it and close the pipe,
        // which ends the presentation on its own anyway.
        try? session.write("0 quit")
        try? session.input.close()
        if !session.wait(5, until: { !session.isRunning }) { session.process.terminate() }
        return true
    }

    func shutdown() {
        for id in Array(sessions.keys) { stop(documentID: id) }
    }
}
