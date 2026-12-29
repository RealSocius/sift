import Foundation
import SiftBridge

/// Keeps the file index between launches, because reading every folder again
/// can take a minute.
enum IndexStorage {
    /// Returns false if there is nothing saved that fits the current rules.
    static func load(into index: FileIndex) -> Bool {
        do {
            let file = try file()
            guard FileManager.default.fileExists(atPath: file.path) else { return false }
            try index.load(path: file.path)
            return true
        } catch {
            logger.error("Could not load the file index: \(error.localizedDescription)")
            return false
        }
    }

    static func save(_ index: FileIndex) {
        do {
            let file = try file()
            try index.save(path: file.path)
            try ApplicationSupport.excludeFromBackups(file)
        } catch {
            logger.error("Could not save the file index: \(error.localizedDescription)")
        }
    }

    static func remove() {
        do {
            let file = try file()
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            try FileManager.default.removeItem(at: file)
        } catch {
            logger.error("Could not delete the file index: \(error.localizedDescription)")
        }
    }

    private static func file() throws -> URL {
        try ApplicationSupport.folder().appendingPathComponent("files.index")
    }
}
