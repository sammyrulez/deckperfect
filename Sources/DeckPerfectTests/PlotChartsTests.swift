import Foundation
import CoreGraphics
import DeckPerfect
import PDFKit

/// Observable Plot charts: typed data, the specification handed to the engine,
/// the theme, diagnostic figures, live datasets and TextBundle conversion.
func runPlotChartsTests(_ t: TestRunner) {
    let scratch = FileManager.default.temporaryDirectory
        .appendingPathComponent("deckperfect-plot-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: scratch) }

    func write(_ text: String, _ name: String, in directory: URL? = nil) -> URL {
        let url = (directory ?? scratch).appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func message(_ body: () throws -> Void) -> String? {
        do { try body(); return nil } catch { return String(describing: error) }
    }

    t.section("Plot charts — data")

    t.test("untyped CSV infers numbers, booleans, strings and null") {
        let rows = try PlotDataLoader.rows(fromCSV: "id,v,ok,name,empty\r\n0001,1.5e2,true,a,\r\n")
        t.equal(rows.count, 1)
        t.close(rows[0]["id"] as? Double ?? -1, 1, 0.001, "0001 becomes a number without a type")
        t.close(rows[0]["v"] as? Double ?? -1, 150, 0.001, "scientific notation")
        t.equal(rows[0]["ok"] as? Bool, true)
        t.equal(rows[0]["name"] as? String, "a", "CRLF does not leak into the last field")
        t.isTrue(rows[0]["empty"] is NSNull, "an empty cell is null")
        t.isTrue(PlotDataLoader.inferred("inf") as? String == "inf", "inf is not a number")
        t.isTrue(PlotDataLoader.inferred("0x1F") as? String == "0x1F", "hex is not a number")
    }

    t.test("declared types: string keeps zeros, number, boolean, date") {
        let types = try PlotDataLoader.types(
            from: ["id": "string", "revenue": "number", "ok": "boolean", "date": "date"],
            source: "test")
        let rows = try PlotDataLoader.rows(
            fromCSV: "id,date,revenue,ok\n0001,2026-01-02,20,TRUE\n,2026-01-05T10:30:00+01:00,,False\n",
            types: types, source: "sales.csv")
        t.equal(rows[0]["id"] as? String, "0001")
        t.equal(rows[1]["id"] as? String, "", "an empty string cell stays a string")
        t.close(rows[0]["revenue"] as? Double ?? 0, 20, 0.001)
        t.isTrue(rows[1]["revenue"] is NSNull, "an empty number is null")
        t.equal(rows[0]["ok"] as? Bool, true, "booleans are case-insensitive")
        t.equal(rows[1]["ok"] as? Bool, false)
        let midnight = (rows[0]["date"] as? [String: Any])?[PlotDataLoader.dateMarker] as? Double
        t.close(midnight ?? 0, 1_767_312_000_000, 0.5, "YYYY-MM-DD is midnight UTC")
        let stamped = (rows[1]["date"] as? [String: Any])?[PlotDataLoader.dateMarker] as? Double
        t.close(stamped ?? 0, 1_767_605_400_000, 0.5, "the explicit zone is honoured")
    }

    t.test("invalid typed values name the file, the column and the row") {
        let types: [String: PlotDataType] = ["revenue": .number]
        let error = message {
            _ = try PlotDataLoader.rows(fromCSV: "revenue\n1\n2\nabc\n", types: types,
                                        source: "sales.csv")
        }
        t.isTrue(error?.contains("sales.csv") == true, "the file: \(error ?? "")")
        t.isTrue(error?.contains("«revenue»") == true, "the column")
        t.isTrue(error?.contains("row 3") == true, "the data row, header excluded")

        t.isTrue(PlotDataLoader.date("2026-01-05T10:30:00") == nil, "a timestamp needs a zone")
        t.isTrue(PlotDataLoader.date("2026-02-30") == nil, "an impossible day")
        t.isTrue(PlotDataLoader.date("2026-01-05T10:30Z") != nil, "seconds are optional")
        t.isTrue(message { _ = try PlotDataLoader.types(from: ["a": "money"], source: "x") }?
            .contains("money") == true, "an unknown type is named")
        t.isTrue(message {
            _ = try PlotDataLoader.rows(fromCSV: "a\n1\n", types: ["b": .number], source: "f.csv")
        }?.contains("«b»") == true, "a declared column that does not exist")
    }

    t.test("JSON datasets: an array, or an object with a data array; null stays null") {
        let array = try PlotDataLoader.rows(
            fromJSON: Data(#"[{"v": "3", "d": null}]"#.utf8), types: ["v": .number, "d": .date])
        t.close(array[0]["v"] as? Double ?? 0, 3, 0.001, "a numeric string typed as number")
        t.isTrue(array[0]["d"] is NSNull, "null remains null")
        let wrapped = try PlotDataLoader.rows(fromJSON: Data(#"{"data": [{"a": 1}, {"a": 2}]}"#.utf8))
        t.equal(wrapped.count, 2)
        t.isTrue(message { _ = try PlotDataLoader.rows(fromJSON: Data(#"{"rows": []}"#.utf8)) } != nil,
                 "an object without data is refused")
        t.isTrue(message { _ = try PlotDataLoader.rows(fromJSON: Data(#"[{"v": true}]"#.utf8),
                                                       types: ["v": .number]) } != nil,
                 "a boolean is not a number")
        let strings = try PlotDataLoader.rows(fromJSON: Data(#"[{"id": 7}]"#.utf8), types: ["id": .string])
        t.equal(strings[0]["id"] as? String, "7")
    }

    t.section("Plot charts — specification")

    func prepare(_ json: String) throws -> PlotSpec { try PlotSpec.prepare(json, baseURL: scratch) }
    func marks(_ spec: PlotSpec) -> [[String: Any]] { spec.request["marks"] as? [[String: Any]] ?? [] }

    t.test("dataFile at the top level is loaded, typed, and inherited by the marks") {
        _ = write("id,date,revenue\n0001,2026-01-01,20\n0002,2026-01-02,35\n", "sales.csv")
        let spec = try prepare("""
        {"dataFile": "sales.csv", "data": [{"ignored": 1}],
         "dataTypes": {"id": "string", "date": "date", "revenue": "number"},
         "title": "Revenue", "marks": [
           {"type": "lineY", "options": {"x": "date", "y": "revenue"}},
           {"type": "ruleY", "data": [0]},
           {"type": "frame"}]}
        """)
        let rows = spec.request["data"] as? [[String: Any]] ?? []
        t.equal(rows.count, 2, "the file wins over inline data")
        t.equal(rows[0]["id"] as? String, "0001")
        t.isTrue(rows[0]["date"] is [String: Any], "dates travel as markers")
        let options = spec.request["options"] as? [String: Any] ?? [:]
        t.equal(options["title"] as? String, "Revenue", "Plot options pass through")
        t.isTrue(options["dataFile"] == nil && options["dataTypes"] == nil && options["data"] == nil,
                 "deckperfect keys do not reach Plot")
        let list = marks(spec)
        t.equal(list[0]["inherit"] as? Bool, true, "a mark without data inherits")
        t.isTrue(list[0]["data"] == nil, "the rows are not copied into the mark")
        t.equal(list[1]["inherit"] as? Bool, false, "a mark with data keeps its own")
        t.equal(list[2]["inherit"] as? Bool, false, "frame takes no data")
        t.equal(spec.datasets.map(\.lastPathComponent), ["sales.csv"])
    }

    t.test("a mark can read its own file, with its own dataTypes; legacy data strings work") {
        _ = write("[{\"k\": \"007\", \"v\": 1}]", "points.json")
        _ = write("a,b\nx,1\n", "legacy.csv")
        let spec = try prepare("""
        {"marks": [
          {"type": "dot", "dataFile": "points.json", "dataTypes": {"k": "string", "v": "number"},
           "options": {"x": "k", "y": "v"}},
          {"type": "barY", "data": "legacy.csv", "options": {"x": "a", "y": "b"}}]}
        """)
        let first = marks(spec)[0]["data"] as? [[String: Any]] ?? []
        t.equal(first.first?["k"] as? String, "007")
        t.equal((marks(spec)[1]["data"] as? [[String: Any]])?.count, 1)
        t.equal(spec.datasets.count, 2)
    }

    t.test("transforms are validated and passed to the engine as written") {
        let spec = try prepare("""
        {"data": [{"region": "N", "revenue": 3}], "marks": [
          {"type": "barY", "transform": {"type": "groupX", "outputs": {"y": "sum"}},
           "options": {"x": "region", "y": "revenue"}},
          {"type": "rectY", "transform": {"type": "binX", "outputs": {"y": "count"}},
           "options": {"x": "revenue", "thresholds": [0, 20, 40], "domain": [0, 40]}}]}
        """)
        let transform = marks(spec)[0]["transform"] as? [String: Any]
        t.equal(transform?["type"] as? String, "groupX")
        t.equal((transform?["outputs"] as? [String: Any])?["y"] as? String, "sum")
        let bin = marks(spec)[1]["options"] as? [String: Any]
        t.equal(bin?["thresholds"] as? [Int], [0, 20, 40], "bin settings stay in options")

        let cases: [(String, String)] = [
            (#"{"type": "stackY", "outputs": {"y": "sum"}}"#, "stackY"),
            (#"{"type": "groupX", "outputs": {"y": "median"}}"#, "median"),
            (#"{"type": "groupX", "outputs": {"r": "mean"}}"#, "«r»"),
            (#"{"type": "groupX"}"#, "outputs"),
            (#"[{"type": "groupX", "outputs": {"y": "count"}}]"#, "chaining"),
        ]
        for (transform, expected) in cases {
            let error = message { _ = try prepare("""
                {"data": [{"region": "N", "revenue": 3}], "marks": [
                  {"type": "barY", "transform": \(transform), "options": {"x": "region", "y": "revenue"}}]}
                """) }
            t.isTrue(error?.contains(expected) == true, "\(expected): \(error ?? "accepted")")
        }
    }

    t.test("unknown and unsupported marks, missing columns and files are reported") {
        let data = #""data": [{"a": 1, "b": 2}]"#
        let cases: [(String, String)] = [
            (#"{\#(data), "marks": [{"type": "madeup"}]}"#, "madeup"),
            (#"{\#(data), "marks": [{"type": "tip", "options": {}}]}"#, "unsupported"),
            (#"{\#(data), "marks": [{"type": "dot", "options": {"x": "a", "y": "nope"}}]}"#, "«nope»"),
            (#"{"dataFile": "absent.csv", "marks": []}"#, "absent.csv"),
            (#"{"dataFile": "https://example.com/a.csv", "marks": []}"#, "remote"),
            (#"{"dataFile": "notes.txt", "marks": []}"#, "notes.txt"),
            (#"{"marks": "dot"}"#, "marks"),
            (#"[1, 2]"#, "object"),
            ("{broken", "JSON"),
        ]
        _ = write("x", "notes.txt")
        for (json, expected) in cases {
            let error = message { _ = try prepare(json) }
            t.isTrue(error?.contains(expected) == true, "\(expected): \(error ?? "accepted")")
        }
        // A constant colour is not a column.
        t.isTrue(message { _ = try prepare(
            #"{\#(data), "marks": [{"type": "dot", "options": {"x": "a", "fill": "red"}}]}"#) } == nil,
            "fill: red is a colour")
    }

    t.test("the x order of the file also holds for the shared data") {
        let spec = try prepare("""
        {"data": [{"m": "jan", "v": 1}, {"m": "feb", "v": 2}, {"m": "mar", "v": 3}],
         "marks": [{"type": "barY", "options": {"x": "m", "y": "v"}}]}
        """)
        let x = (spec.request["options"] as? [String: Any])?["x"] as? [String: Any]
        t.equal(x?["domain"] as? [String], ["jan", "feb", "mar"])
    }

    t.test("dataset references are listed without loading; a TextBundle reads from assets") {
        let fence = #"{"dataFile": "a.csv", "marks": [{"type": "dot", "dataFile": "sub/b.json"}, {"type": "dot", "data": "a.csv"}]}"#
        t.equal(PlotSpec.datasetNames(in: fence), ["a.csv", "sub/b.json"])
        t.equal(PlotSpec.datasetReferences(in: fence, baseURL: scratch).map(\.lastPathComponent),
                ["a.csv", "b.json"])
        t.equal(PlotSpec.datasetNames(in: "{broken"), [])

        let bundle = scratch.appendingPathComponent("talk.textbundle")
        let inside = write("a,b\n1,2\n", "assets/plot-data/a.csv", in: bundle)
        let resolved = try PlotSpec.resolve("a.csv", baseURL: bundle)
        t.equal(resolved.path, inside.standardizedFileURL.path)
    }

    t.section("Plot charts — theme and figures")

    t.test("the palette comes from coloured, visible, distinct theme accents") {
        let white = ColorValue.white
        let palette = PlotTheme.accentPalette(candidates: [
            ColorValue("#A626A4")!, ColorValue("#8A94A3")!, ColorValue("#4F8A2E")!,
            ColorValue("#A72BA5")!, ColorValue("#FAFAF0")!, ColorValue("#C18401")!,
        ], background: white)
        t.equal(palette.map(\.hexString), ["#A626A4", "#4F8A2E", "#C18401"],
                "grey, near-duplicate and invisible colours are left out")
        t.equal(PlotTheme.accentPalette(candidates: [.black, ColorValue("#A626A4")!],
                                        background: white).count, 0,
                "fewer than three accents leave Plot's scheme")
    }

    t.test("a diagnostic figure is a one-page vector PDF that says what is wrong") {
        guard let figure = PlotDiagnostic.drawing(message: "data file not found: «x.csv»",
                                                  textColor: .black, background: .white,
                                                  fontName: "Helvetica") else {
            return t.fail("no figure")
        }
        let text = PDFDocument(data: figure.pdf)?.string ?? ""
        t.isTrue(text.contains(PlotDiagnostic.heading), "the heading: \(text)")
        t.isTrue(text.contains("x.csv"), "the message")
    }

    t.test("Plot composes titles, legends and caption into the figure, when the engine is there") {
        guard PlotEngine.shared.isAvailable else {
            return print("    (skipped: the Observable Plot engine is unavailable)")
        }
        let theme = PlotTheme(text: .black, background: .white,
                              palette: [ColorValue("#A626A4")!, ColorValue("#4F8A2E")!,
                                        ColorValue("#C18401")!])
        let spec = """
        {"width": 480, "height": 280, "title": "Orders by team", "subtitle": "This quarter",
         "caption": "Source: team records", "color": {"legend": true},
         "data": [{"team": "Alpha", "orders": 4}, {"team": "Beta", "orders": 7}],
         "marks": [{"type": "barY", "options": {"x": "team", "y": "orders", "fill": "team"}},
                   {"type": "ruleY", "data": [0]}]}
        """
        guard case .chart(let figure) = PlotEngine.shared.render(spec, theme: theme, baseURL: scratch) else {
            return t.fail("no chart: \(PlotEngine.shared.lastError ?? "?")")
        }
        let text = PDFDocument(data: figure.pdf)?.string ?? ""
        for expected in ["Orders by team", "This quarter", "Source: team records", "Alpha", "Beta"] {
            t.isTrue(text.contains(expected), "«\(expected)» in the figure")
        }
        t.close(Double(figure.size.width), 480, 1, "the figure is as wide as the chart")
        t.isTrue(figure.size.height > 280, "and grows vertically for title, legend and caption")

        // Dates, binning and a continuous legend go through the page too.
        let csv = write("date,units\n2026-01-01,3\n2026-01-02,25\n2026-01-03,41\n", "units.csv")
        let binned = """
        {"dataFile": "\(csv.lastPathComponent)", "dataTypes": {"date": "date"},
         "color": {"legend": true}, "marks": [
          {"type": "rectY", "transform": {"type": "binX", "outputs": {"y": "count"}},
           "options": {"x": "units", "thresholds": [0, 20, 40, 60]}},
          {"type": "dot", "options": {"x": "date", "y": "units", "fill": "units"}}]}
        """
        if case .failure(let error) = PlotEngine.shared.render(binned, theme: theme, baseURL: scratch) {
            t.fail("binned chart: \(error)")
        }

        // A failure in the data is a failure, not a chart.
        guard case .failure(let error) = PlotEngine.shared.render(
            #"{"dataFile": "nowhere.csv", "marks": []}"#, theme: theme, baseURL: scratch) else {
            return t.fail("a missing file must fail")
        }
        t.isTrue(error.contains("nowhere.csv"), "it names the file")
    }

    t.section("Plot charts — live datasets")

    t.test("the monitor tells edits, removals and returns apart") {
        let file = URL(fileURLWithPath: "/virtual/sales.csv")
        var state = DatasetSignature(exists: true, size: 10, modified: Date(timeIntervalSince1970: 1), inode: 7)
        let monitor = DatasetMonitor(files: [file, file]) { _ in state }
        t.equal(monitor.files.count, 1, "duplicates are watched once")
        t.isTrue(monitor.check().isEmpty, "nothing happened")
        state.size = 12
        t.equal(monitor.check()[file], .modified)
        state.inode = 8
        t.equal(monitor.check()[file], .modified, "an atomic replacement is a change")
        state = .missing
        t.equal(monitor.check()[file], .removed)
        t.isTrue(monitor.check().isEmpty, "still missing is not news")
        state = DatasetSignature(exists: true, size: 12, inode: 9)
        t.equal(monitor.check()[file], .restored)
    }

    t.test("events are debounced through the scheduler: one check, one callback") {
        let file = URL(fileURLWithPath: "/virtual/a.csv")
        var exists = true
        var scheduled: [() -> Void] = []
        var received: [[URL: DatasetChange]] = []
        let watcher = DatasetWatcher(
            files: [file],
            state: { _ in exists ? DatasetSignature(exists: true, size: 1) : .missing },
            schedule: { _, work in scheduled.append(work) },
            onChange: { received.append($0) })
        exists = false
        watcher.poke()
        watcher.poke()
        watcher.poke()
        t.equal(scheduled.count, 1, "a burst of events schedules one check")
        scheduled.removeFirst()()
        t.equal(received.count, 1)
        t.equal(received.first?[file], .removed)
        watcher.poke()
        scheduled.removeFirst()()
        t.equal(received.count, 1, "a check with no difference stays silent")
    }

    t.test("the watcher hears a real file being edited, removed and restored") {
        let directory = scratch.appendingPathComponent("live")
        let file = write("a,b\n1,2\n", "data.csv", in: directory)
        var received: [DatasetChange] = []
        let watcher = DatasetWatcher(files: [file], debounce: 0.05) { changes in
            received.append(contentsOf: changes.values)
        }
        watcher.start()
        defer { watcher.stop() }
        func wait(for count: Int) -> Bool {
            let deadline = Date().addingTimeInterval(5)
            while received.count < count, Date() < deadline {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
            }
            return received.count >= count
        }
        try "a,b\n1,2\n3,4\n".write(to: file, atomically: true, encoding: .utf8)
        t.isTrue(wait(for: 1), "the edit is heard")
        t.equal(received.last, .modified)
        try FileManager.default.removeItem(at: file)
        t.isTrue(wait(for: 2), "the removal is heard")
        t.equal(received.last, .removed)
        try "a,b\n5,6\n".write(to: file, atomically: false, encoding: .utf8)
        t.isTrue(wait(for: 3), "the return is heard")
        t.equal(received.last, .restored)
    }

    t.test("datasets map to the slides that read them; those slides are laid out again") {
        _ = write("x,y\na,1\n", "shared.csv")
        let source = """
        # One

        ```plot
        {"dataFile": "shared.csv", "marks": [{"type": "barY", "options": {"x": "x", "y": "y"}}]}
        ```

        ---

        # Two

        ---

        # Three

        ```chart
        {"marks": [{"type": "dot", "dataFile": "shared.csv", "options": {"x": "x", "y": "y"}}]}
        ```
        """
        let deck = DeckParser().parse(source, baseURL: scratch)
        let map = PlotDatasets.slidesByDataset(in: deck, baseURL: scratch)
        t.equal(map.count, 1)
        t.equal(map.values.first, [0, 2])

        let raster = SlideRasterizer(deck: deck,
                                     resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                     images: ImageLoader(baseURL: scratch), forceAutoscale: false)
        let size = CGSize(width: 320, height: 180)
        for index in 0..<3 { _ = raster.image(slideIndex: index, step: 0, pixelSize: size) }
        t.equal(raster.cachedRasterCount, 3)
        raster.invalidate(slides: [0, 2])
        t.equal(raster.cachedRasterCount, 1, "only the slide without charts stays cached")
    }

    t.test("a changed, removed and restored dataset redraws the slide, when the engine is there") {
        guard PlotEngine.shared.isAvailable else {
            return print("    (skipped: the Observable Plot engine is unavailable)")
        }
        let csv = write("x,y\na,1\nb,2\n", "redraw.csv")
        let deck = DeckParser().parse("""
        # Live

        ```plot
        {"dataFile": "redraw.csv", "marks": [{"type": "barY", "options": {"x": "x", "y": "y"}}]}
        ```
        """, baseURL: scratch)
        let raster = SlideRasterizer(deck: deck,
                                     resolver: StylesheetResolver(theme: try BuiltInThemes.theme(named: "plain")),
                                     images: ImageLoader(baseURL: scratch), forceAutoscale: false)
        let size = CGSize(width: 480, height: 270)
        func pixels() -> Data? {
            guard let image = raster.image(slideIndex: 0, step: 0, pixelSize: size),
                  let data = image.dataProvider?.data else { return nil }
            return data as Data
        }
        let first = pixels()
        try "x,y\na,9\nb,2\n".write(to: csv, atomically: true, encoding: .utf8)
        t.equal(pixels(), first, "without invalidation the cached bitmap stays")
        raster.invalidate(slides: [0])
        let edited = pixels()
        t.isTrue(edited != first, "the edited data gives another chart")
        try FileManager.default.removeItem(at: csv)
        raster.invalidate(slides: [0])
        let removed = pixels()
        t.isTrue(removed != edited, "a removed file shows the diagnostic figure")
        try "x,y\na,9\nb,2\n".write(to: csv, atomically: true, encoding: .utf8)
        raster.invalidate(slides: [0])
        t.equal(pixels(), edited, "the restored file brings the same chart back")
    }

    t.section("Plot charts — TextBundle")

    t.test("conversion rewrites datasets and images, keeps what it cannot copy") {
        let project = scratch.appendingPathComponent("project")
        _ = write("a,b\n1,2\n", "data/sales.csv", in: project)
        _ = write("[]", "other/sales.csv", in: project)
        _ = write("png", "img/logo.png", in: project)
        let markdown = """
        # Charts

        ![](img/logo.png)
        ![remote](https://example.com/x.png) ![gone](img/gone.png)

        ```plot, [.desc: "Sales"]
        {
          "dataFile": "data/sales.csv",
          "marks": [{"type": "dot", "dataFile": "other/sales.csv"},
                    {"type": "dot", "dataFile": "missing.csv"},
                    {"type": "dot", "data": "data/sales.csv"}]
        }
        ```

        ```json
        {"dataFile": "data/sales.csv"}
        ```
        """
        let conversion = TextBundle.convert(markdown: markdown, baseURL: project)
        let text = conversion.text
        t.isTrue(text.contains("![](assets/logo.png)"), "the image points into assets")
        t.isTrue(text.contains("https://example.com/x.png"), "a remote image is left alone")
        t.isTrue(text.contains("![gone](img/gone.png)"), "a missing image keeps its reference")
        t.isTrue(text.contains(#""dataFile": "assets/plot-data/sales.csv""#), "the top dataset")
        t.isTrue(text.contains(#""dataFile": "assets/plot-data/sales-2.csv""#),
                 "a second file with the same name gets a suffix")
        t.isTrue(text.contains(#""data": "assets/plot-data/sales.csv""#), "the older spelling too")
        t.isTrue(text.contains(#""dataFile": "missing.csv""#), "a missing dataset keeps its reference")
        t.isTrue(text.contains("```json\n{\"dataFile\": \"data/sales.csv\"}"), "other fences are not charts")
        t.isTrue(text.contains("```plot, [.desc: \"Sales\"]"), "the fence line is untouched")
        t.equal(conversion.datasetCount, 2)
        t.equal(conversion.imageCount, 1)
        t.equal(conversion.warnings.count, 2, "one per missing file: \(conversion.warnings)")
        t.isTrue(conversion.warnings.contains { $0.contains("missing.csv") })
    }

    t.test("the bundle has text.md, info.json and assets, and renders from its assets") {
        let project = scratch.appendingPathComponent("bundle-source")
        _ = write("team,orders\nA,4\nB,7\n", "orders.csv", in: project)
        let deck = write("""
        # Orders

        ```plot
        {"dataFile": "orders.csv", "marks": [{"type": "barY", "options": {"x": "team", "y": "orders"}}]}
        ```
        """, "talk.md", in: project)
        let bundle = scratch.appendingPathComponent("out/talk.textbundle")
        try TextBundle.write(markdownAt: deck, to: bundle)
        let manager = FileManager.default
        t.isTrue(manager.fileExists(atPath: bundle.appendingPathComponent("text.md").path))
        t.isTrue(manager.fileExists(atPath: bundle.appendingPathComponent("assets/plot-data/orders.csv").path))
        let info = try JSONSerialization.jsonObject(
            with: Data(contentsOf: bundle.appendingPathComponent("info.json"))) as? [String: Any]
        t.equal(info?["version"] as? Int, 2)
        t.equal(info?["type"] as? String, "net.daringfireball.markdown")

        // Read back: the text of the bundle, its dataset from the assets.
        let text = TextBundle.markdownFile(for: bundle)
        t.equal(text.lastPathComponent, "text.md")
        let fence = try String(contentsOf: text, encoding: .utf8)
            .components(separatedBy: "```plot\n")[1].components(separatedBy: "\n```")[0]
        let spec = try PlotSpec.prepare(fence, baseURL: bundle)
        t.equal((spec.request["data"] as? [[String: Any]])?.count, 2)

        // Writing again replaces the bundle; a path that is not a bundle is refused.
        try TextBundle.write(markdownAt: deck, to: bundle)
        let plain = write("x", "out/plain.textbundle")
        t.isTrue(message { try TextBundle.write(markdownAt: deck, to: plain) } != nil,
                 "a file in the way is not overwritten")
        t.isTrue(message { try TextBundle.write(markdownAt: deck,
                                                to: scratch.appendingPathComponent("out/x.zip")) } != nil,
                 "the extension is required")
    }
}
