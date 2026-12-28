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
            excludeFromBackups(file)
            try history.removeOld()
            return history
        } catch {
            logger.error("Clipboard history can’t be saved: \(error.localizedDescription)")
            // Without a file, only running out of memory could make this fail.
            return try! ClipboardHistory.temporary()
        }
    }

    /// Backups would keep what the user copied long after Sift deletes it.
    private static func excludeFromBackups(_ file: URL) {
        var file = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            logger.error("Could not exclude the clipboard history from backups: \(error.localizedDescription)")
        }
    }

    private static func file() throws -> URL {
        try ApplicationSupport.folder().appendingPathComponent("clipboard.db")
    }
}
