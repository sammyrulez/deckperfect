import Foundation

/// Where the messages come from and go to. The server only ever sees lines:
/// the stdio transport and the in-memory one of the tests are interchangeable.
public protocol MCPTransport: AnyObject {
    /// The next line, without its terminator; `nil` at the end of the input.
    func readLine() -> String?
    /// Writes one message, followed by a newline.
    func write(_ line: String)
}

/// A tool the server exposes: its description for `tools/list` and the code
/// that runs it. The handler receives arguments already checked against
/// `inputSchema`.
struct MCPTool {
    var name: String
    var title: String
    var description: String
    var inputSchema: JSON
    /// The MCP hints: whether the tool only reads, destroys, repeats harmlessly.
    var readOnly: Bool
    var destructive = false
    var idempotent = false
    var handler: (JSON) throws -> ToolOutput

    var listing: JSON {
        [
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": inputSchema,
            "annotations": [
                "title": .string(title),
                "readOnlyHint": .bool(readOnly),
                "destructiveHint": .bool(destructive),
                "idempotentHint": .bool(idempotent),
                // Local files and local windows only: nothing reaches the network.
                "openWorldHint": false,
            ],
        ]
    }
}

/// What a tool hands back: the structured result, and any extra content
/// blocks (an image, for the render tools that are asked for one).
struct ToolOutput {
    var structured: JSON
    var extraContent: [JSON] = []
}

/// A failure of a tool, reported to the model as a result with `isError`
/// rather than as a protocol error, so that it can read it and try again.
struct ToolError: Error, CustomStringConvertible {
    var code: String
    var message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    var description: String { "\(code): \(message)" }
}

/// The Model Context Protocol server of `deckperfect --mcp`.
///
/// It is a message handler and nothing else: `handle(line:)` takes one
/// JSON-RPC message and returns the answer, so the tests drive it with strings
/// and no subprocess. `run(transport:)` is the loop the command line uses.
///
/// Everything happens on the calling thread, one message at a time. That is
/// deliberate: the WebKit engines (Mermaid, Observable Plot) turn the main run
/// loop by hand while they work, so rendering must stay on the main thread.
public final class MCPServer {
    public struct Configuration {
        /// The version `serverInfo` and `get_app_info` report.
        public var serverVersion: String
        /// Where the user theme library lives.
        public var themeLibraryDirectory: URL
        /// What relative paths resolve against when the call gives no
        /// `workingDirectory` of its own.
        public var workingDirectory: URL
        /// The `deckperfect` executable the presentations are started with.
        /// `nil` turns the presentation tools into errors (the tests).
        public var executableURL: URL?

        public init(serverVersion: String,
                    themeLibraryDirectory: URL = ThemeLibrary.defaultDirectory,
                    workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
                    executableURL: URL? = nil) {
            self.serverVersion = serverVersion
            self.themeLibraryDirectory = themeLibraryDirectory
            self.workingDirectory = workingDirectory
            self.executableURL = executableURL
        }
    }

    /// The versions understood, newest first. The newest is also the answer
    /// to a client asking for one the server does not know.
    public static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    public let configuration: Configuration
    /// The version agreed in `initialize`; `nil` before it.
    public private(set) var negotiatedProtocolVersion: String?
    /// Set by `notifications/initialized`.
    public private(set) var clientIsInitialized = false

    let context: MCPContext
    private(set) var tools: [MCPTool] = []

    public init(configuration: Configuration) {
        self.configuration = configuration
        self.context = MCPContext(configuration: configuration)
        tools = context.allTools()
    }

    /// The names of the tools, in the order `tools/list` gives them.
    public var toolNames: [String] { tools.map(\.name) }

    // MARK: - Loop

    /// Reads until the end of the input. Returns when the client closes stdin,
    /// which is how an MCP client ends a stdio session.
    public func run(transport: MCPTransport) {
        while let line = transport.readLine() {
            if let answer = handle(line: line) { transport.write(answer) }
        }
        context.shutdown()
    }

    // MARK: - Messages

    /// Handles one line: a request (an answer comes back), a notification
    /// (`nil`), or a batch of them. Blank lines are ignored.
    public func handle(line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let message: JSON
        do {
            message = try JSON.parse(trimmed)
        } catch {
            return MCPServer.errorResponse(id: .null, code: -32700, message: "Parse error: \(error)").serialized
        }

        // Batches belong to 2025-03-26 and earlier; answering them costs nothing.
        if case .array(let items) = message {
            guard !items.isEmpty else {
                return MCPServer.errorResponse(id: .null, code: -32600,
                                               message: "Invalid Request: empty batch").serialized
            }
            let answers = items.compactMap(handle(message:))
            return answers.isEmpty ? nil : JSON.array(answers).serialized
        }
        return handle(message: message)?.serialized
    }

    private func handle(message: JSON) -> JSON? {
        guard case .object = message else {
            return MCPServer.errorResponse(id: .null, code: -32600,
                                           message: "Invalid Request: not an object")
        }
        let id = message["id"]
        // A response from the client (to a request the server never sends): ignore.
        if message["method"] == nil, message["result"] != nil || message["error"] != nil { return nil }

        guard message["jsonrpc"] == "2.0", let method = message["method"]?.stringValue else {
            return MCPServer.errorResponse(id: id ?? .null, code: -32600,
                                           message: "Invalid Request: jsonrpc must be \"2.0\" and method a string")
        }
        let params = message["params"] ?? [:]

        // Notifications get no answer, not even an error.
        guard let id else {
            handleNotification(method)
            return nil
        }
        if case .object = id { return MCPServer.errorResponse(id: .null, code: -32600, message: "Invalid Request: bad id") }
        if case .array = id { return MCPServer.errorResponse(id: .null, code: -32600, message: "Invalid Request: bad id") }

        do {
            let result = try dispatch(method: method, params: params)
            return ["jsonrpc": "2.0", "id": id, "result": result]
        } catch let error as RPCError {
            return MCPServer.errorResponse(id: id, code: error.code, message: error.message)
        } catch {
            return MCPServer.errorResponse(id: id, code: -32603, message: "Internal error: \(error)")
        }
    }

    private func handleNotification(_ method: String) {
        switch method {
        case "notifications/initialized":
            clientIsInitialized = true
        default:
            // `notifications/cancelled` and friends: requests are answered one at
            // a time, there is never anything in flight to cancel.
            break
        }
    }

    struct RPCError: Error {
        var code: Int
        var message: String
    }

    private func dispatch(method: String, params: JSON) throws -> JSON {
        switch method {
        case "initialize": return initialize(params)
        case "ping": return [:]
        case "tools/list": return ["tools": .array(tools.map(\.listing))]
        case "tools/call": return try callTool(params)
        case "resources/list": return ["resources": .array(context.documentation.resources)]
        case "resources/templates/list": return ["resourceTemplates": []]
        case "resources/read": return try readResource(params)
        case "prompts/list": return ["prompts": []]
        case "logging/setLevel": return [:]
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Lifecycle

    private func initialize(_ params: JSON) -> JSON {
        let requested = params["protocolVersion"]?.stringValue
        let version = requested.flatMap { MCPServer.supportedProtocolVersions.contains($0) ? $0 : nil }
            ?? MCPServer.supportedProtocolVersions[0]
        negotiatedProtocolVersion = version
        return [
            "protocolVersion": .string(version),
            "capabilities": [
                "tools": ["listChanged": false],
                "resources": ["subscribe": false, "listChanged": false],
            ],
            "serverInfo": [
                "name": "deckperfect",
                "title": "deckperfect",
                "version": .string(configuration.serverVersion),
            ],
            "instructions": .string(MCPServer.instructions),
        ]
    }

    static let instructions = """
        deckperfect renders Deckset-compatible Markdown decks to PDF and PNG and presents them on \
        screen. Open a presentation by absolute path (or relative to the server's working \
        directory, or to an explicit workingDirectory) with open_document and use the returned \
        documentID; documents are re-read from disk when the file changes. Slide numbers are \
        1-based, buildStepIndex is 0-based. render_markdown renders one inline Markdown slide \
        without a source file, with optional theme, aspectRatio (16:9 or 4:3) and \
        assetBaseDirectory. render_slide creates a PNG from one saved slide with pixelWidth and an \
        outputDirectory whose parent exists; export_presentation renders selected or all slides \
        and build steps as PNG or as a one-slide-per-page vector PDF. Theme tools manage the \
        bundled themes (immutable) and a user library of .dptheme packages (a ZIP of theme.json \
        with its images/ and fonts/); a theme: directive in the Markdown wins over apply_theme. Font IDs are exact PostScript names. search_documentation \
        and read_documentation cover the README and the authoring guide.
        """

    // MARK: - Tools

    private func callTool(_ params: JSON) throws -> JSON {
        guard let name = params["name"]?.stringValue else {
            throw RPCError(code: -32602, message: "Invalid params: tools/call needs a tool name")
        }
        guard let tool = tools.first(where: { $0.name == name }) else {
            throw RPCError(code: -32602, message: "Unknown tool: \(name)")
        }
        let arguments = params["arguments"] ?? [:]
        guard case .object = arguments else {
            throw RPCError(code: -32602, message: "Invalid params: arguments must be an object")
        }

        let problems = Schema.validate(arguments, against: tool.inputSchema)
        guard problems.isEmpty else {
            return MCPServer.errorResult(ToolError("INVALID_ARGUMENTS", problems.joined(separator: "; ")))
        }
        do {
            let output = try tool.handler(arguments)
            return [
                "content": .array([["type": "text", "text": .string(output.structured.pretty)]]
                                  + output.extraContent),
                "structuredContent": output.structured,
                "isError": false,
            ]
        } catch let error as ToolError {
            return MCPServer.errorResult(error)
        } catch {
            return MCPServer.errorResult(ToolError("FAILED", "\(error)"))
        }
    }

    static func errorResult(_ error: ToolError) -> JSON {
        [
            "content": [["type": "text", "text": .string(error.description)]],
            "structuredContent": ["error": ["code": .string(error.code), "message": .string(error.message)]],
            "isError": true,
        ]
    }

    static func errorResponse(id: JSON, code: Int, message: String) -> JSON {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }

    // MARK: - Resources

    private func readResource(_ params: JSON) throws -> JSON {
        guard let uri = params["uri"]?.stringValue else {
            throw RPCError(code: -32602, message: "Invalid params: resources/read needs a uri")
        }
        guard let contents = context.documentation.resource(uri: uri) else {
            throw RPCError(code: -32002, message: "Resource not found: \(uri)")
        }
        return ["contents": [contents]]
    }
}

// MARK: - Stdio

/// The transport of `deckperfect --mcp`: lines on stdin, lines on stdout.
///
/// Stdout belongs to the protocol alone. At start-up the real stdout is
/// duplicated onto a private descriptor for the messages, and descriptor 1 is
/// pointed at stderr: anything else that prints — the engine, a library, a
/// stray `print` — lands among the logs and can never corrupt the stream.
public final class StdioTransport: MCPTransport {
    private let output: FileHandle

    public init() {
        // Writing to a projector that has just quit must be an error, not the
        // end of the server.
        signal(SIGPIPE, SIG_IGN)
        let protocolDescriptor = dup(STDOUT_FILENO)
        fflush(stdout)
        dup2(STDERR_FILENO, STDOUT_FILENO)
        output = FileHandle(fileDescriptor: protocolDescriptor, closeOnDealloc: true)
        // The messages are lines: writing must not wait for a buffer to fill.
        setvbuf(stdout, nil, _IOLBF, 0)
    }

    public func readLine() -> String? {
        Swift.readLine(strippingNewline: true)
    }

    public func write(_ line: String) {
        // A client that went away is the end of the session, not a crash.
        try? output.write(contentsOf: Data((line + "\n").utf8))
    }
}

/// An in-memory transport: the input lines are given up front and the output
/// is collected. It is what the tests use to run the real loop.
public final class MemoryTransport: MCPTransport {
    private var input: [String]
    public private(set) var output: [String] = []

    public init(input: [String]) {
        self.input = input
    }

    public func readLine() -> String? {
        input.isEmpty ? nil : input.removeFirst()
    }

    public func write(_ line: String) {
        output.append(line)
    }
}
