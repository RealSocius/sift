import CoreServices
import Foundation

/// Reports changes anywhere inside some folders, including ones that don't
/// exist yet.
final class FolderWatcher {
    /// Groups the many changes that copying one app makes.
    private static let latency: CFTimeInterval = 1

    private let onChange: () -> Void
    private var stream: FSEventStreamRef?

    /// Calls `onChange` on `queue`.
    init(folders: [String], queue: DispatchQueue, onChange: @escaping () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        stream = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
            },
            &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency,
            // Without this, Sift misses a folder that is created later.
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        )
        guard let stream else {
            logger.error("Could not watch for changed apps")
            return
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        if !FSEventStreamStart(stream) { logger.error("Could not watch for changed apps") }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
