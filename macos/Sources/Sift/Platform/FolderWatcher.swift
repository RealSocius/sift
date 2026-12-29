import CoreServices
import Foundation

/// Reports changes anywhere inside some folders, including ones that don't
/// exist yet.
final class FolderWatcher {
    /// Groups the many changes that copying one app makes.
    private static let latency: CFTimeInterval = 1

    /// Owned by the stream, so a report that is still running when the watcher
    /// goes away stays valid.
    private final class Handler {
        /// With the folders that changed, and whether to look below them too.
        let onChange: ([String], Bool) -> Void

        init(_ onChange: @escaping ([String], Bool) -> Void) { self.onChange = onChange }
    }

    private var stream: FSEventStreamRef?

    /// Calls `onChange` on `queue`.
    ///
    /// - Parameter ignored: Folders whose changes cause no work, at most 8.
    init(folders: [String], ignored: [String] = [], queue: DispatchQueue, onChange: @escaping ([String], Bool) -> Void) {
        let handler = Handler(onChange)
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(handler).toOpaque()
        context.retain = { info in
            guard let info else { return nil }
            return UnsafeRawPointer(Unmanaged<Handler>.fromOpaque(info).retain().toOpaque())
        }
        context.release = { info in
            guard let info else { return }
            Unmanaged<Handler>.fromOpaque(info).release()
        }
        stream = FSEventStreamCreate(
            nil,
            { _, info, count, paths, flags, _ in
                guard let info else { return }
                let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                let handler = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
                // Set when macOS lost track of the details.
                let isDeep = { (index: Int) in flags[index] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }
                for (indices, isDeep) in [((0..<count).filter(isDeep), true), ((0..<count).filter { !isDeep($0) }, false)]
                where !indices.isEmpty {
                    handler.onChange(indices.map { String(cString: names[$0]) }, isDeep)
                }
            },
            &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency,
            // Without this, Sift misses a folder that is created later.
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        )
        withExtendedLifetime(handler) {}  // Until the stream has retained it.
        guard let stream else {
            logger.error("Could not watch for changes")
            return
        }
        if !ignored.isEmpty { FSEventStreamSetExclusionPaths(stream, ignored as CFArray) }
        FSEventStreamSetDispatchQueue(stream, queue)
        if !FSEventStreamStart(stream) { logger.error("Could not watch for changes") }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
