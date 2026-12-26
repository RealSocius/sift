import AppKit

/// Without Full Disk Access, Spotlight silently leaves protected folders such
/// as iCloud Drive out of Sift's results.
enum FullDiskAccess {
    /// macOS has no API for this. Only apps with access can open this file,
    /// and trying also makes Sift appear in the list in System Settings.
    static var isGranted: Bool {
        let path = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        guard let file = FileHandle(forReadingAtPath: path) else { return false }
        try? file.close()
        return true
    }

    static func openSettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        NSWorkspace.shared.open(URL(string: pane)!)
    }
}
