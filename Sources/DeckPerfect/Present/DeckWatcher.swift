import Foundation

/// `--watch`: hears a deck's sources change — the Markdown, and the datasets
/// its charts read — and calls back once per save.
///
/// Built on `DatasetWatcher`, which already copes with atomic saves (a new
/// file under the same name) and debounces the bursts of events an editor
/// fires. The difference is that the list of files is not fixed: an edit can
/// add or drop a chart, so after every change the list is asked for again and,
/// when it differs, the watcher is rebuilt on the new one.
///
/// The scheduler and the file state are injectable, and `poke()` stands for a
/// file-system event, as in `DatasetWatcher`: the tests need no disk events.
public final class DeckWatcher {
    private let files: () -> [URL]
    private let debounce: TimeInterval
    private let state: (URL) -> DatasetSignature
    private let schedule: DatasetWatcher.Scheduler?
    private let onChange: ([URL: DatasetChange]) -> Void

    private var watcher: DatasetWatcher?
    private var running = false

    /// The files being watched now, standardised.
    public private(set) var watched: [URL] = []

    public init(files: @escaping () -> [URL], debounce: TimeInterval = 0.15,
                state: @escaping (URL) -> DatasetSignature = DatasetSignature.read,
                schedule: DatasetWatcher.Scheduler? = nil,
                onChange: @escaping ([URL: DatasetChange]) -> Void) {
        self.files = files
        self.debounce = debounce
        self.state = state
        self.schedule = schedule
        self.onChange = onChange
    }

    deinit { stop() }

    public func start() {
        guard !running else { return }
        running = true
        rebuild(on: Self.unique(files()))
    }

    public func stop() {
        running = false
        watcher?.stop()
        watcher = nil
    }

    /// Something may have changed on disk.
    public func poke() { watcher?.poke() }

    private func rebuild(on list: [URL]) {
        watcher?.stop()
        watched = list
        let next = DatasetWatcher(files: list, debounce: debounce, state: state,
                                  schedule: schedule) { [weak self] changes in
            guard let self else { return }
            self.onChange(changes)
            // The callback may have stopped the watcher (the presentation closed).
            guard self.running else { return }
            let now = Self.unique(self.files())
            if Set(now) != Set(self.watched) { self.rebuild(on: now) }
        }
        next.start()
        watcher = next
    }

    private static func unique(_ urls: [URL]) -> [URL] {
        var out: [URL] = []
        for url in urls.map(\.standardizedFileURL) where !out.contains(url) { out.append(url) }
        return out
    }
}

/// What `--watch` listens to for a deck: its Markdown file first, then the
/// datasets of its charts.
public enum DeckSources {
    public static func files(markdown: URL, deck: SlideDeck?) -> [URL] {
        var out = [markdown.standardizedFileURL]
        if let deck {
            let datasets = PlotDatasets.slidesByDataset(in: deck, baseURL: markdown.deletingLastPathComponent())
            out += datasets.keys.sorted { $0.path < $1.path }
        }
        return out
    }
}
