import Foundation

/// What a dataset file looks like at one moment: enough to tell an edit, a
/// removal and a return apart without reading it.
public struct DatasetSignature: Equatable {
    public var exists: Bool
    public var size: UInt64
    public var modified: Date?
    /// Editors that save atomically replace the file: same name, new inode.
    public var inode: UInt64

    public init(exists: Bool, size: UInt64 = 0, modified: Date? = nil, inode: UInt64 = 0) {
        self.exists = exists
        self.size = size
        self.modified = modified
        self.inode = inode
    }

    public static let missing = DatasetSignature(exists: false)

    /// The signature on disk.
    public static func read(_ url: URL) -> DatasetSignature {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return .missing
        }
        return DatasetSignature(
            exists: true,
            size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0,
            modified: attributes[.modificationDate] as? Date,
            inode: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0)
    }
}

public enum DatasetChange: Equatable {
    /// Edited in place or replaced.
    case modified
    /// Gone: the chart shows its diagnostic figure.
    case removed
    /// Back after a removal: the chart recovers.
    case restored
}

/// Compares the dataset files with how they were at the previous check.
///
/// Pure: the file state comes from a function that the tests replace. The
/// watcher calls `check()` whenever the file system says something may have
/// happened; only real differences come out.
public final class DatasetMonitor {
    public let files: [URL]
    private let state: (URL) -> DatasetSignature
    private var last: [URL: DatasetSignature] = [:]

    public init(files: [URL], state: @escaping (URL) -> DatasetSignature = DatasetSignature.read) {
        var unique: [URL] = []
        for file in files.map(\.standardizedFileURL) where !unique.contains(file) { unique.append(file) }
        self.files = unique
        self.state = state
        for file in unique { last[file] = state(file) }
    }

    /// The files that changed since the previous check, and how.
    public func check() -> [URL: DatasetChange] {
        var changes: [URL: DatasetChange] = [:]
        for file in files {
            let now = state(file)
            let before = last[file] ?? .missing
            last[file] = now
            switch (before.exists, now.exists) {
            case (true, false): changes[file] = .removed
            case (false, true): changes[file] = .restored
            case (true, true) where now != before: changes[file] = .modified
            default: break
            }
        }
        return changes
    }
}

/// Watches the dataset files of the charts while the presentation is open.
///
/// Two kinds of `DispatchSource`: one on each parent directory, which hears
/// files being created, deleted and renamed — atomic saves, removals,
/// returns — and one on each file that exists, which hears in-place writes.
/// Every event only schedules a check of `DatasetMonitor`, debounced: an
/// editor saving fires several events, the chart is redrawn once. The file
/// sources are re-armed after every check, since a replaced file is a new
/// file.
///
/// The scheduler is injectable, and `poke()` stands for a file-system event:
/// the tests drive the logic without waiting on the disk.
public final class DatasetWatcher {
    public typealias Scheduler = (TimeInterval, @escaping () -> Void) -> Void

    private let monitor: DatasetMonitor
    private let debounce: TimeInterval
    private let queue: DispatchQueue
    private let schedule: Scheduler
    private let onChange: ([URL: DatasetChange]) -> Void

    private var directorySources: [DispatchSourceFileSystemObject] = []
    private var fileSources: [DispatchSourceFileSystemObject] = []
    private var pending = false
    private var running = false

    public init(files: [URL], debounce: TimeInterval = 0.15, queue: DispatchQueue = .main,
                state: @escaping (URL) -> DatasetSignature = DatasetSignature.read,
                schedule: Scheduler? = nil,
                onChange: @escaping ([URL: DatasetChange]) -> Void) {
        self.monitor = DatasetMonitor(files: files, state: state)
        self.debounce = debounce
        self.queue = queue
        // A run-loop timer, not `asyncAfter`: redrawing a chart spins the run
        // loop while WebKit composes it, and from inside a block of the main
        // dispatch queue the replies WebKit queues there could not arrive.
        self.schedule = schedule ?? { delay, work in
            let timer = Timer(timeInterval: delay, repeats: false) { _ in work() }
            RunLoop.main.add(timer, forMode: .common)
        }
        self.onChange = onChange
    }

    deinit { stop() }

    public var files: [URL] { monitor.files }

    /// Opens the sources. Without files it does nothing.
    public func start() {
        guard !running, !monitor.files.isEmpty else { return }
        running = true
        var directories: [URL] = []
        for file in monitor.files {
            let directory = file.deletingLastPathComponent()
            if !directories.contains(directory) { directories.append(directory) }
        }
        directorySources = directories.compactMap {
            source(for: $0, mask: [.write, .rename, .delete, .link])
        }
        armFileSources()
    }

    public func stop() {
        running = false
        for source in directorySources + fileSources { source.cancel() }
        directorySources = []
        fileSources = []
    }

    /// Something may have changed: a check is scheduled, unless one already is.
    public func poke() {
        guard !pending else { return }
        pending = true
        schedule(debounce) { [weak self] in
            guard let self else { return }
            self.pending = false
            let changes = self.monitor.check()
            if self.running { self.armFileSources() }
            if !changes.isEmpty { self.onChange(changes) }
        }
    }

    private func armFileSources() {
        for source in fileSources { source.cancel() }
        fileSources = monitor.files.compactMap {
            source(for: $0, mask: [.write, .extend, .attrib, .delete, .rename, .revoke])
        }
    }

    private func source(for url: URL, mask: DispatchSource.FileSystemEvent)
        -> DispatchSourceFileSystemObject? {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: mask, queue: queue)
        source.setEventHandler { [weak self] in self?.poke() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }
}

/// Which slides read which dataset: what the live presentation re-renders when
/// a file changes.
public enum PlotDatasets {
    public static func slidesByDataset(in deck: SlideDeck, baseURL: URL) -> [URL: Set<Int>] {
        var out: [URL: Set<Int>] = [:]
        for (index, slide) in deck.slides.enumerated() {
            for block in slide.foreground {
                guard case .plot(let graph) = block else { continue }
                for url in PlotSpec.datasetReferences(in: graph.definition, baseURL: baseURL) {
                    out[url.standardizedFileURL, default: []].insert(index)
                }
            }
        }
        return out
    }
}
