import Foundation
import CoreGraphics

/// Composes Observable Plot charts.
///
/// The specification is the JSON of the `plot` fence. `PlotSpec` reads it in
/// Swift — datasets, types, marks, transforms — and the checked request goes to
/// the page of `WebVectorizer`, where the public Observable Plot (with D3, from
/// `observable-plot.js`) composes the figure in a real DOM and WebKit returns it
/// as a vector PDF page: title, subtitle, legends, chart and caption, in the
/// fonts and colours of the theme (`PlotTheme`).
///
/// Plot's titles, captions and swatch legends are HTML, which only a real DOM
/// can lay out: the page that vectorises already has one, so the chart is
/// composed there.
public final class PlotEngine {
    public static let shared = PlotEngine()

    /// What happened to one chart.
    public enum Outcome {
        case chart(VectorDrawing)
        /// The specification or its data are wrong: the message says how.
        case failure(String)
        /// No engine: the caller shows the JSON, and the warning says what is missing.
        case unavailable
    }

    /// The last error, for the render warning.
    public private(set) var lastError: String?
    /// Every distinct error met so far, in order: one warning each.
    public private(set) var errors: [String] = []

    /// Keyed on the prepared request — data included — and on the theme: a
    /// dataset that changes on disk never serves a stale chart.
    private var cache: [String: VectorDrawing] = [:]

    private init() {}

    public var isAvailable: Bool {
        EngineResources.url(for: .observablePlot) != nil
            && WebVectorizer.shared.isAvailable && WebVectorizer.shared.hasPlot
    }

    public var unavailableReason: String? {
        isAvailable ? nil
            : EngineResources.missingMessage(.observablePlot, feature: "Observable Plot charts")
    }

    /// Composes a chart.
    public func render(_ definition: String, theme: PlotTheme, baseURL: URL) -> Outcome {
        guard isAvailable else { return .unavailable }
        let spec: PlotSpec
        do {
            spec = try PlotSpec.prepare(definition, baseURL: baseURL)
        } catch {
            return failed(String(describing: error))
        }

        var request = spec.request
        request["theme"] = theme.dictionary
        guard let json = try? JSONSerialization.data(withJSONObject: request, options: [.sortedKeys]),
              let key = String(data: json, encoding: .utf8) else {
            return failed("the chart data cannot be serialised")
        }
        let cacheKey = key + theme.background.hexString
        if let cached = cache[cacheKey] { return .chart(cached) }

        guard let page = WebVectorizer.shared.plot(request: request, background: theme.background) else {
            return failed(WebVectorizer.shared.lastError ?? "Observable Plot produced no figure")
        }
        let drawing = VectorDrawing(pdf: page.pdf, size: page.size)
        cache[cacheKey] = drawing
        return .chart(drawing)
    }

    /// The older entry point: a chart, or `nil` with `lastError` set.
    public func drawing(for spec: String, options: GraphOptions,
                        background: ColorValue, textColor: ColorValue,
                        fontFamily: String?, baseURL: URL) -> VectorDrawing? {
        var theme = PlotTheme(text: textColor, background: background, palette: options.colors)
        if let fontFamily { theme.font = "\"\(fontFamily)\", system-ui, sans-serif" }
        theme.titleFont = theme.font
        if case .chart(let drawing) = render(spec, theme: theme, baseURL: baseURL) { return drawing }
        return nil
    }

    private func failed(_ message: String) -> Outcome {
        lastError = message
        if !errors.contains(message) { errors.append(message) }
        return .failure(message)
    }

    // MARK: - Compatibility

    public typealias PlotError = PlotSpec.SpecError

    /// The prepared request of a specification, with its datasets loaded.
    public static func resolvingData(in spec: String, baseURL: URL) throws -> Any {
        try PlotSpec.prepare(spec, baseURL: baseURL).request
    }

    /// See `PlotSpec.preservingSourceOrder`.
    public static func preservingSourceOrder(_ value: Any) -> Any {
        PlotSpec.preservingSourceOrder(value)
    }

    /// CSV with a header row, values inferred. See `PlotDataLoader`.
    public static func parseCSV(_ text: String) -> [[String: Any]]? {
        guard let rows = try? PlotDataLoader.rows(fromCSV: text) else { return nil }
        return rows
    }
}
