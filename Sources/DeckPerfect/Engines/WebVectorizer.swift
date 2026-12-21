import Foundation
import WebKit
import CoreGraphics

/// Turns SVG markup into a vector PDF page, using WebKit.
///
/// It exists because two engines need it: Mermaid, which demands a real DOM to
/// measure text, and Observable Plot, whose figures are HTML around an SVG
/// (titles, captions, swatch legends) with stylesheets and `<text>` elements —
/// things the internal SVG reader does not cover. Both bundles run inside this
/// very page: the real DOM is what they need, and it is already here.
///
/// The key step is `createPDF`: nothing is rasterised, WebKit is asked for the
/// very same page in vector form and that is embedded in the PDF of the
/// presentation. A `WKWebView` works in a process without a user interface too,
/// as long as the run loop is turned by hand.
final class WebVectorizer {
    static let shared = WebVectorizer()

    struct Page {
        let pdf: Data
        let size: CGSize
    }

    /// The last error reported by the page.
    private(set) var lastError: String?

    private var web: WKWebView?
    private var bridge: Bridge?
    private var attempted = false

    private static let startupTimeout: TimeInterval = 20
    private static let renderTimeout: TimeInterval = 30

    private init() {}

    var isAvailable: Bool { loadedWebView() != nil }

    /// `true` when the Mermaid bundle has been loaded into the page.
    private(set) var hasMermaid = false

    /// `true` when the Observable Plot bundle has been loaded into the page.
    private(set) var hasPlot = false

    /// Composes an Observable Plot chart from a request prepared by `PlotSpec`
    /// (`options`, `data`, `marks`) plus `theme`, and returns its PDF page: the
    /// whole figure, titles and legends included.
    func plot(request: [String: Any], background: ColorValue) -> Page? {
        guard loadedWebView() != nil, hasPlot else { return nil }
        var arguments = request
        arguments["background"] = background.hexString
        return call("window.deckperfectPlot", arguments: arguments)
    }

    /// Shows an SVG and returns its PDF page.
    func vectorize(svg: String, background: ColorValue) -> Page? {
        call("window.deckperfectShow", arguments: ["svg": svg, "background": background.hexString])
    }

    /// Composes a Mermaid definition and returns its PDF page.
    func mermaid(definition: String, variables: [String: Any],
                 config: [String: Any] = [:], background: ColorValue) -> Page? {
        guard hasMermaid else { return nil }
        return call("window.deckperfectMermaid",
                    arguments: ["definition": definition, "variables": variables,
                                "config": config,
                                "background": background.hexString])
    }

    // MARK: - Running

    private func call(_ function: String, arguments: [String: Any]) -> Page? {
        guard let web = loadedWebView(), let bridge else { return nil }
        guard let json = try? JSONSerialization.data(withJSONObject: arguments),
              let argument = String(data: json, encoding: .utf8) else { return nil }

        bridge.reset()
        lastError = nil
        web.evaluateJavaScript("\(function)(\(argument))")

        guard WebVectorizer.spin(WebVectorizer.renderTimeout,
                                 until: { bridge.size != nil || bridge.failure != nil }) else {
            lastError = "no answer within \(Int(WebVectorizer.renderTimeout)) seconds"
            return nil
        }
        if let failure = bridge.failure {
            lastError = failure
            return nil
        }
        guard let size = bridge.size, size.width >= 1, size.height >= 1 else {
            lastError = "the result has no usable size"
            return nil
        }

        var pdf: Data?
        var failed = false
        let configuration = WKPDFConfiguration()
        configuration.rect = CGRect(origin: .zero, size: size)
        web.createPDF(configuration: configuration) { result in
            switch result {
            case .success(let data): pdf = data
            case .failure: failed = true
            }
        }
        guard WebVectorizer.spin(WebVectorizer.renderTimeout, until: { pdf != nil || failed }),
              let data = pdf else {
            lastError = "WebKit produced no PDF"
            return nil
        }
        return Page(pdf: data, size: size)
    }

    private func loadedWebView() -> WKWebView? {
        if attempted { return web }
        attempted = true

        let bridge = Bridge()
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(bridge, name: Bridge.name)
        // Mermaid is optional: without it the page still serves to vectorise.
        if let mermaid = EngineResources.source(for: .mermaid) {
            configuration.userContentController.addUserScript(
                WKUserScript(source: mermaid, injectionTime: .atDocumentEnd,
                             forMainFrameOnly: true))
            hasMermaid = true
        }
        // Observable Plot too: D3 and Plot, in that order, in one file.
        if let plot = EngineResources.source(for: .observablePlot) {
            configuration.userContentController.addUserScript(
                WKUserScript(source: plot, injectionTime: .atDocumentEnd,
                             forMainFrameOnly: true))
            hasPlot = true
        }
        configuration.userContentController.addUserScript(
            WKUserScript(source: WebVectorizer.driver, injectionTime: .atDocumentEnd,
                         forMainFrameOnly: true))

        // The frame is only the space to measure in: the PDF page is then
        // cropped to the drawing.
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 4000, height: 4000),
                             configuration: configuration)
        view.loadHTMLString(
            "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head>"
                + "<body style=\"margin:0;padding:0\"></body></html>", baseURL: nil)

        guard WebVectorizer.spin(WebVectorizer.startupTimeout, until: { bridge.isReady }) else {
            hasMermaid = false
            hasPlot = false
            return nil
        }
        if !bridge.hasPlotGlobal { hasPlot = false }
        self.bridge = bridge
        web = view
        return web
    }

    /// Turns the run loop until the condition holds or the time runs out:
    /// WebKit works asynchronously, and everything around it here is synchronous.
    private static func spin(_ seconds: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    private static let driver = """
    window.deckperfectPresent = function (markup, background) {
        document.body.innerHTML = markup;
        var svg = document.querySelector('svg');
        if (!svg) { throw new Error('no <svg> element in the result'); }
        var box = svg.getBoundingClientRect();
        // An SVG with `width:100%` or a `max-width` lies about its size: the PDF
        // needs the real one, or the page comes out skewed.
        svg.setAttribute('width', box.width);
        svg.setAttribute('height', box.height);
        svg.style.maxWidth = 'none';
        svg.style.display = 'block';
        document.body.style.background = background;
        window.webkit.messageHandlers.\(Bridge.name).postMessage({
            event: 'rendered', width: box.width, height: box.height
        });
    };

    window.deckperfectShow = function (request) {
        try {
            window.deckperfectPresent(request.svg, request.background);
        } catch (error) {
            window.webkit.messageHandlers.\(Bridge.name).postMessage({
                event: 'failed', error: String(error && error.message || error)
            });
        }
    };

    window.deckperfectMermaid = function (request) {
        try {
            var settings = {
                startOnLoad: false,
                theme: 'base',
                securityLevel: 'loose',
                htmlLabels: false,
                flowchart: { htmlLabels: false }
            };
            // `config` carries the top-level entries (`look`, `handDrawnSeed`);
            // `themeVariables` stays ours and must be applied last.
            var extra = request.config || {};
            for (var key in extra) { settings[key] = extra[key]; }
            settings.themeVariables = request.variables;
            window.mermaid.initialize(settings);
        } catch (error) {
            window.webkit.messageHandlers.\(Bridge.name).postMessage({
                event: 'failed', error: 'initialize: ' + String(error && error.message || error)
            });
            return;
        }
        window.mermaid.render('deckperfectDiagram', request.definition).then(function (result) {
            window.deckperfectPresent(result.svg, request.background);
        }).catch(function (error) {
            window.webkit.messageHandlers.\(Bridge.name).postMessage({
                event: 'failed', error: String(error && error.message || error)
            });
        });
    };

    \(WebVectorizer.plotDriver)

    window.webkit.messageHandlers.\(Bridge.name).postMessage({
        event: 'ready', plot: typeof window.Plot !== 'undefined'
    });
    """

    /// Receives the messages from the page.
    private final class Bridge: NSObject, WKScriptMessageHandler {
        static let name = "deckperfect"

        private(set) var isReady = false
        /// Whether the Plot bundle actually defined its global: a file that is
        /// there but broken must count as missing.
        private(set) var hasPlotGlobal = false
        private(set) var size: CGSize?
        private(set) var failure: String?

        func reset() {
            size = nil
            failure = nil
        }

        func userContentController(_ controller: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            switch body["event"] as? String {
            case "ready":
                isReady = true
                hasPlotGlobal = body["plot"] as? Bool ?? false
            case "rendered":
                size = CGSize(width: body["width"] as? Double ?? 0,
                              height: body["height"] as? Double ?? 0)
            case "failed":
                failure = (body["error"] as? String) ?? "unknown error"
            default:
                break
            }
        }
    }
}
