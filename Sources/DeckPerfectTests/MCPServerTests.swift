import Foundation
import CoreGraphics
import ImageIO
import DeckPerfect

/// Drives an `MCPServer` through `handle(line:)`, with a temporary directory
/// for decks, outputs and the theme library: no subprocess, no stdio.
private final class MCPHarness {
    let server: MCPServer
    let directory: URL
    private var nextID = 0

    init() {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("deckperfect-mcp-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        server = MCPServer(configuration: MCPServer.Configuration(
            serverVersion: "9.9.9",
            themeLibraryDirectory: directory.appendingPathComponent("Themes"),
            workingDirectory: directory,
            executableURL: nil))
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// Sends a raw line and parses the answer.
    func raw(_ line: String) -> JSON? {
        server.handle(line: line).flatMap { try? JSON.parse($0) }
    }

    func request(_ method: String, _ params: JSON = [:]) -> JSON {
        nextID += 1
        let message: JSON = ["jsonrpc": "2.0", "id": .int(nextID), "method": .string(method), "params": params]
        return raw(message.serialized) ?? .null
    }

    /// Calls a tool and returns `(structuredContent, isError, result)`.
    func call(_ tool: String, _ arguments: JSON = [:]) -> (JSON, Bool, JSON) {
        let response = request("tools/call", ["name": .string(tool), "arguments": arguments])
        let result = response["result"] ?? .null
        return (result["structuredContent"] ?? .null, result["isError"]?.boolValue ?? false, result)
    }

    /// The error code of a failed tool call.
    func errorCode(_ tool: String, _ arguments: JSON) -> String? {
        let (structured, isError, _) = call(tool, arguments)
        return isError ? structured["error"]?["code"]?.stringValue : nil
    }

    @discardableResult
    func write(_ name: String, _ text: String) -> URL {
        let url = directory.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Opens a deck and returns its documentID.
    func open(_ name: String, _ text: String) -> String {
        let url = write(name, text)
        let (structured, _, _) = call("open_document", ["path": .string(url.path)])
        return structured["handle"]?["documentID"]?.stringValue ?? ""
    }
}

private func pngSize(_ path: String) -> CGSize? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return CGSize(width: image.width, height: image.height)
}

private let deckWithEverything = """
    footer: The footer

    # Opening

    ^ Say hello

    ---

    [.build-lists: true]

    # List

    - one
    - two
    - three

    ---

    # Links

    [Go](#nowhere)

    ![](missing-picture.png)
    """

func runMCPServerTests(_ t: TestRunner) {
    t.section("MCP — JSON")

    t.test("strings are escaped onto one line and booleans stay booleans") {
        let value: JSON = ["text": "a\nb\t\"c\"", "flag": true, "n": 3, "x": 1.5]
        let line = value.serialized
        t.isFalse(line.contains("\n"), "one line")
        t.equal(line, #"{"text":"a\nb\t\"c\"","flag":true,"n":3,"x":1.5}"#)
        let back = try JSON.parse(line)
        t.equal(back["flag"], .bool(true))
        t.equal(back["n"]?.intValue, 3)
        t.equal(back["text"]?.stringValue, "a\nb\t\"c\"")
    }

    t.section("MCP — protocol")

    t.test("initialize answers the version the client asks for when it knows it") {
        let h = MCPHarness()
        for version in ["2025-06-18", "2025-03-26", "2024-11-05"] {
            let answer = h.request("initialize", ["protocolVersion": .string(version), "capabilities": [:],
                                                  "clientInfo": ["name": "test", "version": "1"]])
            t.equal(answer["result"]?["protocolVersion"]?.stringValue, version)
        }
        let answer = h.request("initialize", ["protocolVersion": "1999-01-01"])
        t.equal(answer["result"]?["protocolVersion"]?.stringValue, "2025-06-18", "unknown → newest")
        t.equal(answer["result"]?["serverInfo"]?["name"]?.stringValue, "deckperfect")
        t.equal(answer["result"]?["serverInfo"]?["version"]?.stringValue, "9.9.9")
        t.isTrue(answer["result"]?["capabilities"]?["tools"] != nil, "tools capability")
        t.isTrue(answer["result"]?["capabilities"]?["resources"] != nil, "resources capability")
        t.isTrue(answer["result"]?["instructions"]?.stringValue?.contains("documentID") ?? false)
    }

    t.test("initialized is a notification: no answer; ping answers an empty result") {
        let h = MCPHarness()
        t.isTrue(h.server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        t.isTrue(h.server.clientIsInitialized)
        let pong = h.request("ping")
        t.equal(pong["result"], [:])
        t.equal(pong["id"]?.intValue, 1)
    }

    t.test("protocol errors are JSON-RPC errors") {
        let h = MCPHarness()
        t.equal(h.request("no/such/method")["error"]?["code"]?.intValue, -32601)
        let parse = h.raw("{not json")
        t.equal(parse?["error"]?["code"]?.intValue, -32700)
        t.equal(parse?["id"], .null)
        t.equal(h.raw(#"{"id":1,"method":"ping"}"#)?["error"]?["code"]?.intValue, -32600, "no jsonrpc")
        t.equal(h.raw("42")?["error"]?["code"]?.intValue, -32600, "not an object")
        t.equal(h.request("tools/call", ["name": "no_such_tool"])["error"]?["code"]?.intValue, -32602)
        t.equal(h.request("tools/call", ["name": "ping", "arguments": "x"])["error"]?["code"]?.intValue, -32602)
        t.isTrue(h.server.handle(line: "   ") == nil, "blank lines are ignored")
    }

    t.test("a batch gets an array of answers") {
        let h = MCPHarness()
        let answer = h.raw(#"[{"jsonrpc":"2.0","id":1,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"},{"jsonrpc":"2.0","id":2,"method":"ping"}]"#)
        t.equal(answer?.arrayValue?.count, 2)
    }

    t.test("tools/list has every tool with a valid object schema") {
        let h = MCPHarness()
        let tools = h.request("tools/list")["result"]?["tools"]?.arrayValue ?? []
        let names = tools.compactMap { $0["name"]?.stringValue }
        let expected = ["get_app_info", "open_document", "close_document", "get_document_state",
                        "inspect_slides", "inspect_slide_content", "inspect_slide_layout", "read_slide_source",
                        "render_markdown", "render_slide", "export_presentation", "list_themes", "inspect_theme",
                        "apply_theme", "create_theme", "import_pptx_theme", "customize_theme", "rename_theme", "remove_theme",
                        "list_fonts", "inspect_font", "list_font_substitutes", "search_documentation",
                        "read_documentation", "start_presentation", "stop_presentation", "navigate_presentation",
                        "preview_themes", "set_document_theme"]
        t.equal(names, expected)
        for tool in tools {
            let name = tool["name"]?.stringValue ?? "?"
            let schema = tool["inputSchema"] ?? .null
            t.equal(schema["type"]?.stringValue, "object", "\(name): type")
            t.equal(schema["additionalProperties"], .bool(false), "\(name): closed")
            let properties = (schema["properties"]?.objectValue ?? []).map(\.0)
            for required in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] {
                t.isTrue(properties.contains(required), "\(name): required «\(required)» is a property")
            }
            for (property, definition) in schema["properties"]?.objectValue ?? [] {
                t.isTrue(definition["type"]?.stringValue != nil, "\(name).\(property) has a type")
            }
            t.isFalse((tool["description"]?.stringValue ?? "").isEmpty, "\(name): description")
            t.isTrue(tool["annotations"]?["readOnlyHint"] != nil, "\(name): annotations")
        }
    }

    t.test("arguments that do not match the schema are a tool error the model can read") {
        let h = MCPHarness()
        let (structured, isError, result) = h.call("render_slide", ["documentID": 3, "bogus": true])
        t.isTrue(isError)
        t.equal(structured["error"]?["code"]?.stringValue, "INVALID_ARGUMENTS")
        let text = result["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        t.isTrue(text.contains("bogus") && text.contains("slideNumber") && text.contains("expected string"), text)
    }

    t.test("the loop over a transport writes one answer per request and nothing for notifications") {
        let h = MCPHarness()
        let transport = MemoryTransport(input: [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
        ])
        h.server.run(transport: transport)
        t.equal(transport.output.count, 2)
        for line in transport.output {
            t.isFalse(line.contains("\n"), "one line per message")
            t.isTrue((try? JSON.parse(line)) != nil, "valid JSON")
        }
    }

    t.test("get_app_info reports version, protocol and tools") {
        let h = MCPHarness()
        let (info, isError, _) = h.call("get_app_info")
        t.isFalse(isError)
        t.equal(info["version"]?.stringValue, "9.9.9")
        t.equal(info["presentationAvailable"], .bool(false))
        t.equal(info["tools"]?.arrayValue?.count, h.server.toolNames.count)
        t.isTrue(info["themeLibraryDirectory"]?.stringValue?.hasSuffix("Themes") ?? false)
    }

    t.section("MCP — documentation")

    t.test("search finds a section of the authoring guide and read returns it") {
        let h = MCPHarness()
        let (found, isError, _) = h.call("search_documentation", ["query": "presenter notes"])
        t.isFalse(isError)
        let ids = found["results"]?.arrayValue?.compactMap { $0["topicID"]?.stringValue } ?? []
        t.isTrue(ids.contains("authoring/presenter-notes"), "\(ids)")
        let (topic, _, _) = h.call("read_documentation", ["topicID": "authoring/presenter-notes"])
        t.isTrue(topic["markdown"]?.stringValue?.hasPrefix("### Presenter notes") ?? false)
        let (index, _, _) = h.call("read_documentation", ["topicID": "index"])
        t.isTrue(index["markdown"]?.stringValue?.contains("readme/installation") ?? false)
        t.equal(h.errorCode("read_documentation", ["topicID": "readme/nope"]), "TOPIC_NOT_FOUND")
    }

    t.test("headings inside code fences are not topics") {
        let h = MCPHarness()
        let (index, _, _) = h.call("read_documentation", ["topicID": "index"])
        // AUTHORING.md shows `# First slide` inside a fence: an example, not a section.
        t.isFalse(index["markdown"]?.stringValue?.contains("First slide") ?? true)
    }

    t.test("the documentation is also a set of resources") {
        let h = MCPHarness()
        let resources = h.request("resources/list")["result"]?["resources"]?.arrayValue ?? []
        let uris = resources.compactMap { $0["uri"]?.stringValue }
        t.isTrue(uris.contains("deckperfect://docs/index"))
        t.isTrue(uris.contains("deckperfect://docs/authoring/4-code"), "sections by heading")
        t.isTrue(uris.contains("deckperfect://docs/readme/mcp-server"), "the README as built, this section included")
        let read = h.request("resources/read", ["uri": "deckperfect://docs/authoring/4-code"])
        let contents = read["result"]?["contents"]?.arrayValue?.first
        t.equal(contents?["mimeType"]?.stringValue, "text/markdown")
        t.isTrue(contents?["text"]?.stringValue?.hasPrefix("## 4. Code") ?? false)
        t.equal(h.request("resources/read", ["uri": "deckperfect://docs/zzz"])["error"]?["code"]?.intValue, -32002)
    }

    t.section("MCP — documents")

    t.test("open_document by absolute and relative path, once per file") {
        let h = MCPHarness()
        let url = h.write("talks/deck.md", deckWithEverything)
        let (first, isError, _) = h.call("open_document", ["path": .string(url.path)])
        t.isFalse(isError)
        let id = first["handle"]?["documentID"]?.stringValue ?? ""
        t.equal(first["handle"]?["slideCount"]?.intValue, 3)
        t.equal(first["handle"]?["theme"]?["themeID"]?.stringValue, "plain")
        let (again, _, _) = h.call("open_document", ["path": "deck.md",
                                                     "workingDirectory": .string(h.directory.appendingPathComponent("talks").path)])
        t.equal(again["handle"]?["documentID"]?.stringValue, id, "same file, same document")
        t.equal(again["handle"]?["alreadyOpen"], .bool(true))
        let (relative, _, _) = h.call("open_document", ["path": "talks/deck.md"])
        t.equal(relative["handle"]?["documentID"]?.stringValue, id, "relative to the server's directory")
        t.equal(h.errorCode("open_document", ["path": "nope.md"]), "FILE_NOT_FOUND")
        t.equal(h.errorCode("open_document", ["path": "x.md", "workingDirectory": "relative"]), "INVALID_ARGUMENTS")
    }

    t.test("a document is re-read when its file changes") {
        let h = MCPHarness()
        let id = h.open("deck.md", "# One")
        let (before, _, _) = h.call("get_document_state", ["documentID": .string(id)])
        t.equal(before["slideCount"]?.intValue, 1)
        h.write("deck.md", "# One\n\n---\n\n# Two\n\n---\n\n# Three")
        let (after, _, _) = h.call("get_document_state", ["documentID": .string(id)])
        t.equal(after["slideCount"]?.intValue, 3)
        t.isTrue(before["revision"] != after["revision"], "new revision")
    }

    t.test("close_document forgets the document") {
        let h = MCPHarness()
        let id = h.open("deck.md", "# One")
        let (closed, isError, _) = h.call("close_document", ["documentID": .string(id)])
        t.isFalse(isError)
        t.equal(closed["closed"], .bool(true))
        t.equal(h.errorCode("get_document_state", ["documentID": .string(id)]), "DOCUMENT_NOT_FOUND")
        t.equal(h.errorCode("close_document", ["documentID": .string(id)]), "DOCUMENT_NOT_FOUND")
    }

    t.section("MCP — inspection")

    t.test("inspect_slides reports titles, builds, notes and warnings per slide") {
        let h = MCPHarness()
        let id = h.open("deck.md", deckWithEverything)
        let (result, isError, _) = h.call("inspect_slides", ["documentID": .string(id)])
        t.isFalse(isError)
        let slides = result["slides"]?.arrayValue ?? []
        t.equal(slides.count, 3)
        t.equal(slides.first?["title"]?.stringValue, "Opening")
        t.equal(slides.first?["presenterNoteCount"]?.intValue, 1)
        t.equal(slides[safe: 1]?["buildStepCount"]?.intValue, 4, "build-lists: one step per item + 1")
        let warnings = slides[safe: 2]?["warnings"]?.arrayValue?.compactMap(\.stringValue) ?? []
        t.isTrue(warnings.contains { $0.contains("#nowhere") }, "\(warnings)")
        t.isTrue(warnings.contains { $0.contains("missing-picture.png") }, "\(warnings)")
        t.equal(slides.first?["warnings"]?.arrayValue?.count, 0, "slide 1 is clean")
        let (page, _, _) = h.call("inspect_slides", ["documentID": .string(id), "limit": 2])
        t.equal(page["nextSlideNumber"]?.intValue, 3)
        t.equal(h.errorCode("inspect_slides", ["documentID": .string(id), "startSlideNumber": 9]), "SLIDE_NOT_FOUND")
    }

    t.test("inspect_slide_content returns the semantic tree and the build steps") {
        let h = MCPHarness()
        let id = h.open("deck.md", deckWithEverything)
        let (content, isError, _) = h.call("inspect_slide_content", ["documentID": .string(id), "slideNumber": 2])
        t.isFalse(isError)
        let blocks = content["groups"]?.arrayValue?.first?["blocks"]?.arrayValue ?? []
        t.equal(blocks.first?["type"]?.stringValue, "heading")
        t.equal(blocks[safe: 1]?["type"]?.stringValue, "list")
        t.equal(blocks[safe: 1]?["items"]?.arrayValue?.count, 3)
        let steps = content["buildSteps"]?.arrayValue ?? []
        t.equal(steps.count, 4)
        t.equal(steps.first?["visibleListItems"]?.intValue, 0)
        t.equal(steps.last?["visibleListItems"]?.intValue, 3)
        let (first, _, _) = h.call("inspect_slide_content", ["documentID": .string(id), "slideNumber": 1])
        t.equal(first["presenterNotes"]?.arrayValue?.first?.stringValue, "Say hello")
        t.equal(first["footer"]?.stringValue, "The footer")
        t.equal(h.errorCode("inspect_slide_content", ["documentID": .string(id), "slideNumber": 4]), "SLIDE_NOT_FOUND")
        t.equal(h.errorCode("inspect_slide_content", ["documentID": .string(id), "slideNumber": 1,
                                                      "expectedDocumentRevision": .string(String(repeating: "0", count: 64))]),
                "REVISION_MISMATCH")
    }

    t.test("inspect_slide_layout says whether the content fits, with node frames") {
        let h = MCPHarness()
        let long = (1...60).map { "Line \($0) of a paragraph that goes on" }.joined(separator: "\n\n")
        let id = h.open("deck.md", "# Short\n\n---\n\n\(long)")
        let (result, isError, _) = h.call("inspect_slide_layout", ["documentID": .string(id)])
        t.isFalse(isError)
        let slides = result["slides"]?.arrayValue ?? []
        t.equal(slides.first?["contentFits"], .bool(true))
        t.equal(slides[safe: 1]?["contentFits"], .bool(false))
        t.equal(slides.first?["contentNodes"]?.arrayValue?.first?["kind"]?.stringValue, "heading1")
        t.isTrue((slides.first?["contentNodes"]?.arrayValue?.first?["frame"]?["width"]?.doubleValue ?? 0) > 0)
        let (bare, _, _) = h.call("inspect_slide_layout", ["documentID": .string(id), "includeNodes": false])
        t.isTrue(bare["slides"]?.arrayValue?.first?["contentNodes"] == nil)
    }

    t.test("read_slide_source returns each slide's Markdown and line range") {
        let h = MCPHarness()
        let source = "theme: Dark\nfooter: x\n\n# One\n\n---\n\n<!-- a comment -->\n# Two\n\nText\n\n---\n\n[.hide-footer]\n\n---\n\n# Three"
        let id = h.open("deck.md", source)
        let (result, isError, _) = h.call("read_slide_source", ["documentID": .string(id), "limit": 5])
        t.isFalse(isError)
        t.equal(result["metadata"]?["markdown"]?.stringValue, "theme: Dark\nfooter: x")
        let slides = result["slides"]?.arrayValue ?? []
        t.equal(slides.count, 3, "the directive-only chunk makes no slide")
        t.equal(slides.first?["markdown"]?.stringValue, "# One")
        t.equal(slides.first?["startLine"]?.intValue, 4)
        t.equal(slides[safe: 1]?["markdown"]?.stringValue, "<!-- a comment -->\n# Two\n\nText")
        t.equal(slides[safe: 1]?["startLine"]?.intValue, 8)
        t.equal(slides[safe: 1]?["endLine"]?.intValue, 11)
        t.equal(slides[safe: 2]?["markdown"]?.stringValue, "# Three")
        t.equal(slides[safe: 2]?["startLine"]?.intValue, 19)
        let (one, _, _) = h.call("read_slide_source", ["documentID": .string(id)])
        t.equal(one["slides"]?.arrayValue?.count, 1, "one slide by default")
        t.equal(one["nextSlideNumber"]?.intValue, 2)
    }

    t.test("read_slide_source counts CRLF lines as an editor does") {
        let h = MCPHarness()
        let id = h.open("crlf.md", "# One\r\n\r\n---\r\n\r\n# Two\r\nText")
        let (result, _, _) = h.call("read_slide_source", ["documentID": .string(id), "startSlideNumber": 2])
        t.equal(result["slides"]?.arrayValue?.first?["startLine"]?.intValue, 5)
        t.equal(result["slides"]?.arrayValue?.first?["endLine"]?.intValue, 6)
    }

    t.section("MCP — rendering")

    t.test("render_markdown writes one PNG at the requested width and aspect ratio") {
        let h = MCPHarness()
        let (result, isError, _) = h.call("render_markdown", ["markdown": "# Hello", "pixelWidth": 800,
                                                              "outputDirectory": "out"])
        t.isFalse(isError)
        let path = result["path"]?.stringValue ?? ""
        t.equal(path, h.directory.appendingPathComponent("out/slide.png").path)
        t.equal(pngSize(path), CGSize(width: 800, height: 450))
        let (square, _, _) = h.call("render_markdown", ["markdown": "# Hello", "pixelWidth": 800,
                                                        "outputDirectory": "out43", "aspectRatio": ["width": 8, "height": 6],
                                                        "theme": ["identifier": "dark", "variant": "2"]])
        t.equal(pngSize(square["path"]?.stringValue ?? ""), CGSize(width: 800, height: 600))
        t.equal(square["theme"]?["variantName"]?.stringValue, "forest")
        let (inline, _, raw) = h.call("render_markdown", ["markdown": "# Hi", "pixelWidth": 64,
                                                          "outputDirectory": "inline", "includeImage": true])
        t.isTrue(inline["path"] != nil)
        t.equal(raw["content"]?.arrayValue?.last?["type"]?.stringValue, "image")
    }

    t.test("the theme argument of render_markdown wins over the Markdown's directive") {
        let h = MCPHarness()
        let (result, _, _) = h.call("render_markdown", ["markdown": "theme: Dark\n\n# Hi", "pixelWidth": 64,
                                                        "outputDirectory": "t1", "theme": ["identifier": "ink"]])
        t.equal(result["theme"]?["themeID"]?.stringValue, "ink")
        let (directive, _, _) = h.call("render_markdown", ["markdown": "theme: Dark\n\n# Hi", "pixelWidth": 64,
                                                           "outputDirectory": "t2"])
        t.equal(directive["theme"]?["themeID"]?.stringValue, "dark")
    }

    t.test("render_markdown errors: two slides, odd ratios, existing output, missing parent") {
        let h = MCPHarness()
        t.equal(h.errorCode("render_markdown", ["markdown": "# A\n\n---\n\n# B", "pixelWidth": 100,
                                                "outputDirectory": "o1"]), "NOT_ONE_SLIDE")
        t.equal(h.errorCode("render_markdown", ["markdown": "# A", "pixelWidth": 100, "outputDirectory": "o2",
                                                "aspectRatio": ["width": 21, "height": 9]]), "UNSUPPORTED_ASPECT_RATIO")
        _ = h.call("render_markdown", ["markdown": "# A", "pixelWidth": 100, "outputDirectory": "o3"])
        t.equal(h.errorCode("render_markdown", ["markdown": "# A", "pixelWidth": 100, "outputDirectory": "o3"]),
                "OUTPUT_EXISTS")
        let (_, overwritten, _) = h.call("render_markdown", ["markdown": "# B", "pixelWidth": 100,
                                                             "outputDirectory": "o3", "overwrite": true])
        t.isFalse(overwritten)
        t.equal(h.errorCode("render_markdown", ["markdown": "# A", "pixelWidth": 100,
                                                "outputDirectory": "no/such/parent/out"]), "PARENT_NOT_FOUND")
        t.equal(h.errorCode("render_markdown", ["markdown": "# A", "pixelWidth": 100, "outputDirectory": "o4",
                                                "theme": ["identifier": "nope"]]), "THEME_NOT_FOUND")
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: h.directory.path)) ?? []
        t.isFalse(leftovers.contains { $0.hasPrefix(".") }, "no temporary directory left behind: \(leftovers)")
    }

    t.test("render_slide renders one build step of a saved slide") {
        let h = MCPHarness()
        let id = h.open("deck.md", deckWithEverything)
        let (result, isError, _) = h.call("render_slide", ["documentID": .string(id), "slideNumber": 2,
                                                           "buildStepIndex": 1, "pixelWidth": 320,
                                                           "outputDirectory": "slide2"])
        t.isFalse(isError)
        t.isTrue(result["path"]?.stringValue?.hasSuffix("slide2/slide-002-build-2.png") ?? false)
        t.equal(pngSize(result["path"]?.stringValue ?? ""), CGSize(width: 320, height: 180))
        let (final, _, _) = h.call("render_slide", ["documentID": .string(id), "slideNumber": 1,
                                                    "pixelWidth": 320, "outputDirectory": "slide1"])
        t.isTrue(final["path"]?.stringValue?.hasSuffix("slide-001.png") ?? false)
        t.equal(h.errorCode("render_slide", ["documentID": .string(id), "slideNumber": 2, "buildStepIndex": 9,
                                             "pixelWidth": 320, "outputDirectory": "x"]), "BUILD_STEP_NOT_FOUND")
        t.equal(h.errorCode("render_slide", ["documentID": .string(id), "slideNumber": 1,
                                             "pixelWidth": 9000, "outputDirectory": "x"]), "INVALID_ARGUMENTS")
    }

    t.test("export_presentation as PNG with every build, and as PDF") {
        let h = MCPHarness()
        let id = h.open("deck.md", deckWithEverything)
        let (png, isError, _) = h.call("export_presentation", ["documentID": .string(id), "format": "png",
                                                               "builds": "all", "pixelWidth": 200,
                                                               "outputPath": "frames"])
        t.isFalse(isError)
        t.equal(png["frameCount"]?.intValue, 6, "1 + 4 + 1 frames")
        let files = (try? FileManager.default.contentsOfDirectory(
            atPath: h.directory.appendingPathComponent("frames").path))?.sorted() ?? []
        t.equal(files.first, "slide-001-build-1.png")
        t.equal(files.count, 6)

        let (pdf, pdfError, _) = h.call("export_presentation", ["documentID": .string(id), "format": "pdf",
                                                                "outputPath": "deck.pdf"])
        t.isFalse(pdfError)
        let url = URL(fileURLWithPath: pdf["outputPath"]?.stringValue ?? "")
        t.equal(CGPDFDocument(url as CFURL)?.numberOfPages, 3)
        let (one, _, _) = h.call("export_presentation", ["documentID": .string(id), "format": "pdf",
                                                         "slideNumber": 2, "builds": "all", "outputPath": "two.pdf"])
        t.equal(one["frameCount"]?.intValue, 4)

        t.equal(h.errorCode("export_presentation", ["documentID": .string(id), "format": "pdf",
                                                    "pixelWidth": 10, "outputPath": "x.pdf"]), "INVALID_ARGUMENTS")
        t.equal(h.errorCode("export_presentation", ["documentID": .string(id), "format": "png",
                                                    "outputPath": "y"]), "INVALID_ARGUMENTS")
        t.equal(h.errorCode("export_presentation", ["documentID": .string(id), "format": "pdf",
                                                    "outputPath": "deck.pdf"]), "OUTPUT_EXISTS")
    }

    t.section("MCP — themes")

    t.test("list_themes lists the bundled themes with their variants") {
        let h = MCPHarness()
        let (result, isError, _) = h.call("list_themes")
        t.isFalse(isError)
        let themes = result["themes"]?.arrayValue ?? []
        t.equal(themes.compactMap { $0["themeID"]?.stringValue },
                ["plain", "dark", "ink", "zodiak", "folio", "signal", "rally"])
        t.equal(themes[safe: 1]?["variants"]?.arrayValue?.count, 2)
        t.equal(themes.first?["builtIn"], .bool(true))
        let (page, _, _) = h.call("list_themes", ["limit": 2])
        t.equal(page["nextOffset"]?.intValue, 2)
    }

    t.test("inspect_theme resolves styles and lists what can be customised") {
        let h = MCPHarness()
        let (theme, isError, _) = h.call("inspect_theme", ["themeID": "ink"])
        t.isFalse(isError)
        t.equal(theme["resolvedStyles"]?["regular"]?["styles"]?["paragraph"]?["font"]?.stringValue, "Georgia")
        t.equal(theme["resolvedStyles"]?["headerOnly"]?["styles"]?["header1"]?["size"]?.doubleValue, 86)
        t.isTrue(theme["customizableStyles"]?["code"] != nil)
        t.equal(h.errorCode("inspect_theme", ["themeID": "ink", "variantID": "7"]), "VARIANT_NOT_FOUND")
    }

    t.test("import_pptx_theme saves a PowerPoint file's look into the library") {
        let h = MCPHarness()
        _ = try PowerPointFixture().write(to: h.directory.appendingPathComponent("Brand.pptx"))
        let (imported, isError, _) = h.call("import_pptx_theme", ["path": "Brand.pptx"])
        t.isFalse(isError)
        t.equal(imported["theme"]?["themeID"]?.stringValue, "brand")
        t.equal(imported["theme"]?["variants"]?.arrayValue?.count, 3)
        t.isTrue(imported["found"]?.arrayValue?.isEmpty == false, "says what it found")
        t.equal(imported["warnings"]?.arrayValue?.count, 0)
        let (listed, _, _) = h.call("list_themes")
        t.isTrue(listed.serialized.contains("\"brand\""), "listed in the library")
        t.equal(h.errorCode("import_pptx_theme", ["path": "Brand.pptx"]), "NAME_TAKEN")
        let (renamed, renamedError, _) = h.call("import_pptx_theme", ["path": "Brand.pptx", "name": "Brand 2"])
        t.isFalse(renamedError)
        t.equal(renamed["theme"]?["themeID"]?.stringValue, "brand-2")
        t.equal(h.errorCode("import_pptx_theme", ["path": "missing.pptx"]), "FILE_NOT_FOUND")

        var withPicture = PowerPointFixture()
        withPicture.background = #"<a:blipFill><a:blip r:embed="rId9"/><a:stretch/></a:blipFill>"#
        withPicture.media["ppt/media/image1.png"] = grayRamp()
        _ = try withPicture.write(to: h.directory.appendingPathComponent("Photo Brand.pptx"))
        let (pictured, picturedError, _) = h.call("import_pptx_theme", ["path": "Photo Brand.pptx"])
        t.isFalse(picturedError)
        t.equal(pictured["theme"]?["themeID"]?.stringValue, "photo-brand")
        let saved = h.directory.appendingPathComponent("Themes/photo-brand.dptheme")
        let package = try ThemePackage(contentsOf: saved)
        t.equal(Array(package.files.keys), ["images/background.png"], "the picture inside the theme package")
        t.isFalse(FileManager.default.fileExists(atPath: h.directory.appendingPathComponent("Themes/photo-brand").path),
                  "no folder beside the package")
        let (inspected, _, _) = h.call("inspect_theme", ["themeID": "photo-brand"])
        t.isTrue(inspected.serialized.contains("images/background.png"), "relative path in the theme JSON")
    }

    t.test("create, customise, rename, apply and remove a library theme") {
        let h = MCPHarness()
        let (created, isError, _) = h.call("create_theme", ["themeID": "dark", "variantID": "forest",
                                                            "name": "My Talk"])
        t.isFalse(isError)
        t.equal(created["theme"]?["themeID"]?.stringValue, "my-talk")
        t.equal(created["theme"]?["variants"]?.arrayValue?.count, 1, "only the chosen variant")
        t.equal(h.errorCode("create_theme", ["themeID": "dark", "name": "my talk"]), "NAME_TAKEN")

        let (_, customError, _) = h.call("customize_theme", ["themeID": "my-talk", "changes": [
            "backgroundColor": "#112233", "textScale": 1.5, "textColor": "#eeeeee",
            "styles": [["kind": "code", "fontID": "Menlo-Regular"], ["kind": "list", "bulletCharacter": "→"]],
        ]])
        t.isFalse(customError)
        _ = h.call("customize_theme", ["themeID": "my-talk", "changes": ["textScale": 1.5]])
        let (inspected, _, _) = h.call("inspect_theme", ["themeID": "my-talk"])
        let regular = inspected["resolvedStyles"]?["regular"]
        t.equal(regular?["backgroundColor"]?.stringValue, "#112233")
        t.equal(regular?["styles"]?["paragraph"]?["size"]?.doubleValue, 45, "30 × 1.5, applied once")
        t.equal(regular?["styles"]?["code"]?["font"]?.stringValue, "Menlo-Regular")
        t.equal(regular?["unorderedListBullet"]?.stringValue, "→")
        t.equal(regular?["styles"]?["strong"]?["color"]?.stringValue, "#EEEEEE", "bold follows the text colour")
        t.equal(h.errorCode("customize_theme", ["themeID": "dark", "changes": ["textColor": "#000000"]]),
                "BUILT_IN_THEME")
        t.equal(h.errorCode("customize_theme", ["themeID": "my-talk", "changes": [
            "styles": [["kind": "text", "fontID": "No-Such-Font-Anywhere"]]]]), "FONT_NOT_FOUND")
        t.equal(h.errorCode("customize_theme", ["themeID": "my-talk", "changes": [
            "styles": [["kind": "table", "fontID": "Menlo-Regular"]]]]), "INVALID_ARGUMENTS")
        t.equal(h.errorCode("customize_theme", ["themeID": "my-talk",
                                                "expectedRevision": .string(String(repeating: "a", count: 64)),
                                                "changes": ["textColor": "#000000"]]), "REVISION_MISMATCH")

        let (renamed, _, _) = h.call("rename_theme", ["themeID": "my-talk", "name": "Keynote"])
        t.equal(renamed["theme"]?["themeID"]?.stringValue, "my-talk", "identity kept")
        t.equal(renamed["theme"]?["name"]?.stringValue, "Keynote")

        // A deck naming the theme in its directive finds it in the library.
        let byDirective = h.open("directive.md", "theme: Keynote\n\n# Hi")
        let (state, _, _) = h.call("get_document_state", ["documentID": .string(byDirective)])
        t.equal(state["theme"]?["themeID"]?.stringValue, "my-talk")
        t.equal(state["theme"]?["source"]?.stringValue, "directive")

        let plainDeck = h.open("plain.md", "# Hi")
        let (applied, _, _) = h.call("apply_theme", ["documentID": .string(plainDeck), "themeID": "ink"])
        t.equal(applied["theme"]?["themeID"]?.stringValue, "ink")
        t.equal(applied["theme"]?["source"]?.stringValue, "applied")
        t.equal(applied["overriddenByDirective"], .bool(false))
        let (overridden, _, _) = h.call("apply_theme", ["documentID": .string(byDirective), "themeID": "ink"])
        t.equal(overridden["overriddenByDirective"], .bool(true))
        t.equal(overridden["theme"]?["themeID"]?.stringValue, "my-talk", "the directive wins")

        t.equal(h.errorCode("remove_theme", ["themeID": "my-talk"]), "THEME_IN_USE")
        _ = h.call("close_document", ["documentID": .string(byDirective)])
        let (removed, removeError, _) = h.call("remove_theme", ["themeID": "my-talk"])
        t.isFalse(removeError)
        t.equal(removed["removed"], .bool(true))
        t.equal(h.errorCode("remove_theme", ["themeID": "plain"]), "BUILT_IN_THEME")
        t.equal(h.errorCode("rename_theme", ["themeID": "my-talk", "name": "x"]), "THEME_NOT_FOUND")
    }

    t.test("library themes are saved as packages, and a plain JSON theme becomes one when changed") {
        let h = MCPHarness()
        _ = h.call("create_theme", ["themeID": "ink", "name": "Packed"])
        let packed = h.directory.appendingPathComponent("Themes/packed.dptheme")
        let bytes = try Data(contentsOf: packed)
        t.isTrue(ThemePackage.isArchive(bytes), "a ZIP archive")
        t.isTrue(try ZipArchive(data: bytes).entries["theme.json"] != nil, "with theme.json inside")

        // A theme from before packages: plain JSON with a picture beside it.
        let themes = h.directory.appendingPathComponent("Themes")
        try FileManager.default.createDirectory(at: themes.appendingPathComponent("legacy"),
                                                withIntermediateDirectories: true)
        try grayRamp().write(to: themes.appendingPathComponent("legacy/background.png"))
        var json = try JSON.parse(BuiltInThemes.source(named: "plain")!)
        var variant = json["variants"]!.arrayValue![0]
        var base = variant["base"]!
        base.set("backgroundImage", "legacy/background.png")
        variant.set("base", base)
        json.set("variants", [variant])
        json.set("identifier", "legacy")
        json.set("name", "Legacy")
        let plainFile = themes.appendingPathComponent("legacy.json")
        try json.pretty.write(to: plainFile, atomically: true, encoding: .utf8)
        let legacy = themes.appendingPathComponent("legacy.dptheme")
        let (listed, _, _) = h.call("list_themes")
        t.isTrue(listed.serialized.contains("\"legacy\""), "the plain JSON theme still loads")

        let (_, customError, _) = h.call("customize_theme", ["themeID": "legacy",
                                                             "changes": ["backgroundColor": "#102030"]])
        t.isFalse(customError)
        t.isFalse(FileManager.default.fileExists(atPath: plainFile.path), "the plain JSON file is replaced")
        let converted = try ThemePackage(contentsOf: legacy)
        t.isTrue(ThemePackage.isArchive(try Data(contentsOf: legacy)), "rewritten as a package")
        t.equal(converted.files["images/background.png"], grayRamp(), "the picture packed in")
        t.isTrue(converted.source.contains("images/background.png"), "the JSON points inside the package")
        // The picture beside it is no longer needed.
        try FileManager.default.removeItem(at: themes.appendingPathComponent("legacy"))
        let (renamed, renameError, _) = h.call("rename_theme", ["themeID": "legacy", "name": "Legacy 2"])
        t.isFalse(renameError)
        t.equal(renamed["theme"]?["name"]?.stringValue, "Legacy 2")
        t.equal(try ThemePackage(contentsOf: legacy).files["images/background.png"], grayRamp(),
                "the picture survives a rewrite")
        let (cloned, cloneError, _) = h.call("create_theme", ["themeID": "legacy", "name": "Clone"])
        t.isFalse(cloneError)
        t.equal(cloned["theme"]?["themeID"]?.stringValue, "clone")
        t.equal(try ThemePackage(contentsOf: themes.appendingPathComponent("clone.dptheme"))
                    .files["images/background.png"], grayRamp(), "a clone carries the picture")
    }

    t.test("an applied library theme deleted from disk falls back to Plain with a warning") {
        let h = MCPHarness()
        _ = h.call("create_theme", ["themeID": "ink", "name": "Gone"])
        let id = h.open("deck.md", "# Hi")
        _ = h.call("apply_theme", ["documentID": .string(id), "themeID": "gone"])
        try? FileManager.default.removeItem(at: h.directory.appendingPathComponent("Themes/gone.dptheme"))
        let (state, isError, _) = h.call("get_document_state", ["documentID": .string(id)])
        t.isFalse(isError)
        t.equal(state["theme"]?["themeID"]?.stringValue, "plain")
        let (slides, _, _) = h.call("inspect_slides", ["documentID": .string(id)])
        let warnings = slides["documentWarnings"]?.arrayValue?.compactMap(\.stringValue) ?? []
        t.isTrue(warnings.contains { $0.contains("gone") }, "\(warnings)")
    }

    t.section("MCP — fonts")

    t.test("list_fonts searches installed faces by PostScript name, family and traits") {
        let h = MCPHarness()
        let (result, isError, _) = h.call("list_fonts", ["query": "Menlo"])
        t.isFalse(isError)
        let ids = result["fonts"]?.arrayValue?.compactMap { $0["fontID"]?.stringValue } ?? []
        t.isTrue(ids.contains("Menlo-Regular"), "\(ids)")
        let (mono, _, _) = h.call("list_fonts", ["monospaced": true, "limit": 50])
        t.isTrue(mono["fonts"]?.arrayValue?.allSatisfy { $0["monospaced"] == .bool(true) } ?? false)
        t.equal(h.errorCode("list_fonts", ["limit": 500]), "INVALID_ARGUMENTS")
    }

    t.test("inspect_font finds exact PostScript names and never substitutes") {
        let h = MCPHarness()
        let (menlo, _, _) = h.call("inspect_font", ["fontID": "Menlo-Bold"])
        t.equal(menlo["available"], .bool(true))
        t.equal(menlo["family"]?.stringValue, "Menlo")
        t.equal(menlo["bold"], .bool(true))
        t.equal(menlo["monospaced"], .bool(true))
        let (missing, isError, _) = h.call("inspect_font", ["fontID": "Nope-NotAFont"])
        t.isFalse(isError)
        t.equal(missing["available"], .bool(false))
    }

    t.test("list_font_substitutes shows the open-font catalogue") {
        let h = MCPHarness()
        let (result, _, _) = h.call("list_font_substitutes")
        let entries = result["entries"]?.arrayValue ?? []
        t.isFalse(entries.isEmpty)
        t.isTrue(entries.allSatisfy { ["installed", "fallback", "absent"].contains($0["state"]?.stringValue ?? "") })
    }

    t.section("MCP — presentation")

    t.test("navigate_presentation moves the position of a stopped presentation") {
        let h = MCPHarness()
        let id = h.open("deck.md", deckWithEverything)
        func go(_ action: String, _ extra: JSON = [:]) -> (Int?, Int?) {
            var arguments: JSON = ["documentID": .string(id), "action": .string(action)]
            for (key, value) in extra.objectValue ?? [] { arguments.set(key, value) }
            let (state, _, _) = h.call("navigate_presentation", arguments)
            let position = state["presentation"]?["position"]
            return (position?["slideNumber"]?.intValue, position?["buildStepIndex"]?.intValue)
        }
        t.isTrue(go("next") == (2, 0))
        t.isTrue(go("next") == (2, 1), "build steps")
        t.isTrue(go("previous") == (2, 0))
        t.isTrue(go("previous") == (1, 0))
        t.isTrue(go("previous") == (1, 0), "stays at the start")
        t.isTrue(go("last") == (3, 0))
        t.isTrue(go("next") == (3, 0), "stays at the end")
        t.isTrue(go("previous") == (2, 3), "back onto the last step of the previous slide")
        t.isTrue(go("first") == (1, 0))
        t.isTrue(go("go_to_slide", ["slideNumber": 3]) == (3, 0))
        t.isTrue(go("previous_slide") == (2, 0))
        t.isTrue(go("next_slide") == (3, 0))
        t.equal(h.errorCode("navigate_presentation", ["documentID": .string(id), "action": "go_to_slide"]),
                "INVALID_ARGUMENTS")
        t.equal(h.errorCode("navigate_presentation", ["documentID": .string(id), "action": "go_to_slide",
                                                      "slideNumber": 8]), "SLIDE_NOT_FOUND")
    }

    t.test("start and stop without a projector to run") {
        let h = MCPHarness()
        let id = h.open("deck.md", "# One")
        t.equal(h.errorCode("start_presentation", ["documentID": .string(id), "mode": "windowed"]), "UNSUPPORTED_MODE")
        t.equal(h.errorCode("start_presentation", ["documentID": .string(id)]), "PRESENTATION_UNAVAILABLE")
        let (stopped, isError, _) = h.call("stop_presentation", ["documentID": .string(id)])
        t.isFalse(isError, "already stopped is success")
        t.equal(stopped["wasRunning"], .bool(false))
        t.equal(stopped["presentation"]?["running"], .bool(false))
    }

    t.test("the projector's control channel: commands and position lines") {
        t.isTrue(PresentationControl.parse("7 next")! == ("7", .navigate(.next)))
        t.isTrue(PresentationControl.parse("8 goto 3 1")! == ("8", .navigate(.goTo(slide: 3, step: 1))))
        t.isTrue(PresentationControl.parse("9 quit")! == ("9", .quit))
        t.isTrue(PresentationControl.parse("9 goto x") == nil)
        t.isTrue(PresentationControl.parse("dance") == nil)
        let line = PresentationControl.positionLine(id: "4", PresentationPosition(slide: 2, step: 1), blacked: true)
        let back = PresentationControl.parsePosition(line)
        t.equal(back?.id, "4")
        t.equal(back?.position, PresentationPosition(slide: 2, step: 1))
        t.equal(back?.blacked, true)
    }

    t.test("a projector jump lands where the stopped preview would") {
        let deck = DeckParser().parse(deckWithEverything, baseURL: URL(fileURLWithPath: "/tmp"))
        guard let model = PresentationModel(deck: deck) else { return t.fail("model") }
        model.go(to: PresentationNavigation.last.apply(to: model.position, in: deck))
        t.equal(model.position, PresentationPosition(slide: 2, step: 0))
        model.go(to: PresentationPosition(slide: 1, step: 99))
        t.equal(model.position, PresentationPosition(slide: 1, step: 3), "clamped to the last step")
    }

    t.section("MCP — theme picker")

    let threeSlides = "# Title\n\n---\n\n# Points\n\n- a\n- b\n\n---\n\n```swift\nlet x = 1\n```\n"

    t.test("preview_themes overview") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        let (result, isError, raw) = h.call("preview_themes", ["documentID": .string(id), "cellPixelWidth": 96])
        t.isFalse(isError, "\(result)")
        let images = (raw["content"]?.arrayValue ?? []).filter { $0["type"]?.stringValue == "image" }
        t.equal(images.count, 1)
        t.equal(images.first?["mimeType"]?.stringValue, "image/png")
        let variants = ThemeChoice.bundled().reduce(0) { $0 + $1.document.variants.count }
        let cells = result["cells"]?.arrayValue ?? []
        t.equal(cells.count, variants)
        t.isTrue(cells.contains { $0["label"]?.stringValue == "Plain 1" }, "Plain 1 is offered")
        t.equal(result["sampleSlides"], [1, 2, 3])
        t.equal(result["documentRevision"]?.stringValue?.count, 64)
    }

    t.test("preview_themes close-up") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        let (result, isError, _) = h.call("preview_themes", ["documentID": .string(id), "themeIDs": ["folio"],
                                                             "cellPixelWidth": 96])
        t.isFalse(isError, "\(result)")
        let cells = result["cells"]?.arrayValue ?? []
        let folio = ThemeChoice.bundled().first { $0.id == "folio" }!
        t.equal(cells.count, folio.document.variants.count * 3)
        t.equal(Set(cells.compactMap { $0["row"]?.intValue }).count, folio.document.variants.count)
    }

    t.test("preview_themes bad slide") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        t.equal(h.errorCode("preview_themes", ["documentID": .string(id), "slideNumbers": [99]]), "SLIDE_NOT_FOUND")
        t.equal(h.errorCode("preview_themes", ["documentID": .string(id), "themeIDs": ["nope"]]), "THEME_NOT_FOUND")
    }

    t.test("set_document_theme writes") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        let (preview, _, _) = h.call("preview_themes", ["documentID": .string(id), "themeIDs": ["folio"],
                                                        "cellPixelWidth": 64])
        let (result, isError, _) = h.call("set_document_theme", [
            "documentID": .string(id), "themeID": "folio", "variantID": "3",
            "expectedDocumentRevision": preview["documentRevision"] ?? .null])
        t.isFalse(isError, "\(result)")
        t.equal(result["line"]?.stringValue, "theme: Folio, 3")
        let text = (try? String(contentsOf: h.directory.appendingPathComponent("deck.md"), encoding: .utf8)) ?? ""
        t.isTrue(text.hasPrefix("theme: Folio, 3\n\n# Title"), text)
        let (state, _, _) = h.call("get_document_state", ["documentID": .string(id)])
        t.equal(state["theme"]?["themeID"]?.stringValue, "folio")
        t.equal(state["theme"]?["variantID"]?.stringValue, "3")
        t.equal(state["theme"]?["source"]?.stringValue, "directive")
        t.equal(state["revision"], result["documentRevision"])
    }

    t.test("set_document_theme revision mismatch") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        t.equal(h.errorCode("set_document_theme", ["documentID": .string(id), "themeID": "folio", "variantID": "3",
                                                   "expectedDocumentRevision": "x"]), "REVISION_MISMATCH")
        let text = (try? String(contentsOf: h.directory.appendingPathComponent("deck.md"), encoding: .utf8)) ?? ""
        t.equal(text, threeSlides)
    }

    t.test("library name fallback") {
        let h = MCPHarness()
        let id = h.open("deck.md", threeSlides)
        let (created, _, _) = h.call("create_theme", ["themeID": "dark", "name": "Talk, dark"])
        let themeID = created["theme"]?["themeID"]?.stringValue ?? ""
        let (preview, _, _) = h.call("preview_themes", ["documentID": .string(id), "themeIDs": .array([.string(themeID)]),
                                                        "cellPixelWidth": 64])
        t.isTrue((preview["cells"]?.arrayValue ?? []).allSatisfy {
            $0["label"]?.stringValue?.hasPrefix(themeID + " ") ?? false }, "the label shows what is written")
        let (result, isError, _) = h.call("set_document_theme", ["documentID": .string(id),
                                                                 "themeID": .string(themeID), "variantID": "1"])
        t.isFalse(isError, "\(result)")
        t.equal(result["line"]?.stringValue, "theme: \(themeID), 1")
        t.isFalse((result["warnings"]?.arrayValue ?? []).isEmpty, "library themes warn about the CLI")
        let (state, _, _) = h.call("get_document_state", ["documentID": .string(id)])
        t.equal(state["theme"]?["themeID"]?.stringValue, themeID)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
