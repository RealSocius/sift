import Foundation
import SiftBridge

enum ClipboardStorage {
    /// False if the user has never kept a history.
    static var exists: Bool {
        guard let file = try? file() else { return false }
        return FileManager.default.fileExists(atPath: file.path)
    }

    /// Keeps the history in Application Support. If that fails it still works,
    /// but only until Sift quits.
    static func open() -> ClipboardHistory {
        do {
            let file = try file()
            let history = try ClipboardHistory.withFile(path: file.path)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            try ApplicationSupport.excludeFromBackups(file)
            try history.removeOld()
            return history
        } catch {
            logger.error("Clipboard history can’t be saved: \(error.localizedDescription)")
            // Without a file, only running out of memory could make this fail.
            return try! ClipboardHistory.temporary()
        }
    }

    private static func file() throws -> URL {
        try ApplicationSupport.folder().appendingPathComponent("clipboard.db")
    }
}
