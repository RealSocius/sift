import Foundation
import Observation
import SiftBridge

/// Where file results come from.
enum FileSource: String, CaseIterable {
    case spotlight, sift

    static let key = "fileSource"
    static let standard = FileSource.sift

    static var saved: FileSource {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? standard
    }
}

/// Builds Sift's own file index and keeps it up to date. Use it on the main
/// thread; the work happens in the background.
@Observable
final class FileIndexer {
    /// Nil while it is off or reads the disk for the first time. Spotlight steps
    /// in then.
    private(set) var index: FileIndex?
    private(set) var count = 0
    /// Folders macOS keeps from Sift. Spotlight still knows what is in them.
    private(set) var unreadable: [String] = []

    @ObservationIgnored private let queue = DispatchQueue(label: "dev.sift.Sift.index", qos: .utility)
    @ObservationIgnored private var watchers: [FolderWatcher] = []
    /// Tells results of the current index from those of one since turned off.
    @ObservationIgnored private var generation = 0

    /// Follows the setting.
    func refresh() {
        let isWanted = FileSearchSetting.isOn && FileSource.saved == .sift
        if isWanted, watchers.isEmpty { start() }
        if !isWanted {
            if !watchers.isEmpty { stop() }
            // Also without a running index: Sift may have quit before it could.
            IndexStorage.remove()
        }
    }

    /// Whether it reads the disk for the first time.
    var isReading: Bool { index == nil && !watchers.isEmpty }

    /// Keeps the changes since the last scan.
    func save() {
        if let index { IndexStorage.save(index) }
    }

    /// Builds an index and waits for it.
    static func makeIndex() -> FileIndex {
        let index = FileIndex(roots: roots, rules: ClutterFilter.indexRules(home: home))
        index.scan()
        return index
    }

    /// Without links, because macOS reports changes that way.
    private static let home: String = {
        guard let path = realpath(NSHomeDirectory(), nil) else { return NSHomeDirectory() }
        defer { free(path) }
        return String(cString: path)
    }()
    private static let iCloudDrive = home + "/Library/Mobile Documents"

    private static var roots: [String] {
        FullDiskAccess.isGranted ? [home, iCloudDrive] : [home]
    }

    /// Busy folders that the index leaves out anyway.
    private static let ignored = ["Library", ".Trash", ".cache", ".cargo", ".npm", ".rustup", ".docker", "go/pkg"]
        .map { home + "/" + $0 }

    private func start() {
        generation += 1
        let generation = generation
        let index = FileIndex(roots: Self.roots, rules: ClutterFilter.indexRules(home: Self.home))
        // Watches before the scan, so no change falls in between.
        watchers = Self.roots.map { root in
            let ignored = root == Self.home ? Self.ignored : []
            return FolderWatcher(folders: [root], ignored: ignored, queue: queue) { [weak self] paths, isDeep in
                index.update(paths: paths, isDeep: isDeep)
                self?.publish(index, generation)
            }
        }
        queue.async { [weak self] in
            if IndexStorage.load(into: index) { self?.publish(index, generation) }
            // Finds what changed while Sift wasn't running.
            let duration = ContinuousClock().measure { index.scan() }
            logger.info("Indexed files in \(String(describing: duration), privacy: .public)")
            self?.publish(index, generation)
            IndexStorage.save(index)
        }
    }

    private func stop() {
        generation += 1
        watchers = []
        queue.async { IndexStorage.remove() }  // After a scan that is still running.
        index = nil
        count = 0
        unreadable = []
    }

    private func publish(_ index: FileIndex, _ generation: Int) {
        let count = Int(index.count())
        let unreadable = index.unreadable()
        DispatchQueue.main.async { [self] in
            guard generation == self.generation else { return }
            self.index = index
            self.count = count
            self.unreadable = unreadable
        }
    }
}
