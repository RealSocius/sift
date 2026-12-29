import AppKit
import Observation

/// Something with an icon that macOS provides.
enum IconSource: Hashable {
    case file(String)
    case settingsPage(String)

    fileprivate var systemImage: NSImage {
        switch self {
        case .file(let path): NSWorkspace.shared.icon(forFile: path)
        case .settingsPage(let path): SettingsPages.icon(path)
        }
    }
}

/// An icon that appears once it is drawn.
@Observable
final class Icon {
    fileprivate(set) var image: NSImage?
}

/// Draws icons in the background and remembers them. macOS can take a second
/// for a new icon, and typing mustn't wait for that. Use it on the main thread.
final class IconLoader {
    static let shared = IconLoader()
    static let size: CGFloat = 32

    /// For sharp screens.
    private static let scale: CGFloat = 2
    private static let maxIcons = 1000

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 4
        return queue
    }()
    private var icons: [IconSource: Icon] = [:]

    func icon(for source: IconSource) -> Icon {
        if let known = icons[source] { return known }
        if icons.count >= Self.maxIcons { icons = [:] }
        let icon = Icon()
        icons[source] = icon
        queue.addOperation {
            let image = Self.draw(source)
            DispatchQueue.main.async { icon.image = image }
        }
        return icon
    }

    /// Draws icons before they are needed.
    func prepare(_ sources: [IconSource]) {
        sources.forEach { _ = icon(for: $0) }
    }

    /// Forgets icons that may have changed.
    func reset() {
        icons = [:]
    }

    /// The slow part is turning the icon into pixels, not getting it.
    private static func draw(_ source: IconSource) -> NSImage? {
        var area = NSRect(x: 0, y: 0, width: size * scale, height: size * scale)
        guard let pixels = source.systemImage.cgImage(forProposedRect: &area, context: nil, hints: nil) else {
            logger.error("Could not draw an icon")
            return nil
        }
        return NSImage(cgImage: pixels, size: NSSize(width: size, height: size))
    }
}
