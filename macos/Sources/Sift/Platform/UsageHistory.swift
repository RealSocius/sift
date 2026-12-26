import Foundation
import SiftBridge

enum UsageHistory {
    /// An engine that remembers usage in Application Support. If that fails
    /// Sift still works, but forgets on quit.
    static func makeEngine() -> SiftEngine {
        do {
            let folder = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appendingPathComponent("Sift")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try SiftEngine.withHistory(path: folder.appendingPathComponent("usage.db").path)
        } catch {
            logger.error("Usage history is unavailable: \(error.localizedDescription)")
            return SiftEngine()
        }
    }
}
