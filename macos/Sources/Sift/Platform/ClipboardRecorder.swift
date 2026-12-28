import AppKit
import Observation
import SiftBridge

/// Remembers what the user copies. Use it on the main thread.
@Observable
final class ClipboardRecorder {
    /// macOS has no notification for this. Checking only compares a number.
    private static let checkInterval: TimeInterval = 0.5
    private static let cleanupInterval: TimeInterval = 24 * 3600

    /// macOS doesn't let Sift read the clipboard, or would ask every time.
    private(set) var isBlocked = false

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private(set) lazy var history = ClipboardStorage.open()
    @ObservationIgnored private let pasteboard: NSPasteboard
    /// Serial, so entries stay in order.
    @ObservationIgnored private let queue = DispatchQueue(label: "dev.sift.Sift.clipboard", qos: .utility)
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var cleanupTimer: Timer?
    @ObservationIgnored private var lastChange = 0
    /// Apps that were active since the last check. The user may copy something
    /// and switch to another app before Sift notices.
    @ObservationIgnored private var activeApps: Set<String> = []
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// Follows the setting.
    func refresh() {
        updateAccess()
        if ClipboardSetting.isOn, timer == nil { start() }
        if !ClipboardSetting.isOn { stop() }
    }

    /// Deletes old entries now and once a day, even while the setting is off.
    func startCleanup() {
        guard cleanupTimer == nil else { return }
        removeOld()
        let timer = Timer(timeInterval: Self.cleanupInterval, repeats: true) { [weak self] _ in self?.removeOld() }
        timer.tolerance = Self.cleanupInterval / 10
        RunLoop.main.add(timer, forMode: .common)
        cleanupTimer = timer
    }

    /// Whether anything is stored, also from before the setting was turned off.
    var hasEntries: Bool {
        guard ClipboardStorage.exists else { return false }
        return (try? history.search(query: "", limit: 1).isEmpty) == false
    }

    func clear() throws {
        try history.clear()
        onChange()
    }

    /// Puts an entry back on the clipboard. Returns false if it is gone.
    func copy(_ id: Int64) throws -> Bool {
        recordChange()
        guard let content = try history.content(id: id) else { return false }
        pasteboard.clearContents()
        switch content {
        case .text(let text): pasteboard.setString(text, forType: .string)
        case .image(let image): pasteboard.setData(image.png, forType: .png)
        }
        lastChange = pasteboard.changeCount
        try history.recordUse(id: id)
        return true
    }

    /// Remembers what was copied since the last check.
    func recordChange() {
        let change = pasteboard.changeCount
        guard timer != nil else { return }
        // Apps clear the clipboard first; without types the content is yet to come.
        if change != lastChange, pasteboard.types?.isEmpty != false { return }
        let frontmost = NSWorkspace.shared.frontmostApplication
        let current = Set([frontmost?.bundleIdentifier].compactMap(\.self))
        let possibleSources = activeApps.union(current)
        activeApps = current
        guard change != lastChange else { return }
        lastChange = change
        updateAccess()
        guard !isBlocked, possibleSources.isDisjoint(with: IgnoredApps.saved),
              let copied = ClipboardReader.read(pasteboard) else { return }
        let source = frontmost?.localizedName
        queue.async { [weak self, history] in
            guard let content = ClipboardReader.makeContent(from: copied) else {
                logger.error("Could not read a copied image")
                return
            }
            do {
                try history.add(content: content, source: source)
            } catch {
                logger.error("Could not save what was copied: \(error.localizedDescription)")
                return
            }
            DispatchQueue.main.async { self?.onChange() }
        }
    }

    private func removeOld() {
        guard ClipboardStorage.exists else { return }
        queue.async { [history] in
            do {
                try history.removeOld()
            } catch {
                logger.error("Could not delete old clipboard entries: \(error.localizedDescription)")
            }
        }
    }

    private func start() {
        // What was copied before the user turned this on stays private.
        lastChange = pasteboard.changeCount
        let timer = Timer(timeInterval: Self.checkInterval, repeats: true) { [weak self] _ in self?.recordChange() }
        timer.tolerance = Self.checkInterval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier { self?.activeApps.insert(id) }
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        activeApps = []
    }

    private func updateAccess() {
        guard #available(macOS 15.4, *) else { return }
        isBlocked = [.ask, .alwaysDeny].contains(pasteboard.accessBehavior)
    }
}
