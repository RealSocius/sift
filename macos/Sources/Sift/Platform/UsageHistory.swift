import Foundation
import SiftBridge

enum UsageHistory {
    /// An engine that remembers usage in Application Support. If that fails
    /// Sift still works, but forgets on quit.
    static func makeEngine() -> SiftEngine {
        do {
            let file = try ApplicationSupport.folder().appendingPathComponent("usage.db")
            return try SiftEngine.withHistory(path: file.path)
        } catch {
            logger.error("Usage history is unavailable: \(error.localizedDescription)")
            return SiftEngine()
        }
    }
}
