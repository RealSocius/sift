import AppKit
import SwiftUI

/// The panes of the settings, with their icons in the title bar.
final class SettingsTabs: NSTabViewController {
    /// The same for all, so that the window stays still when switching.
    static let size = NSSize(width: 560, height: 480)

    init(model: SettingsModel) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        preferredContentSize = Self.size
        add(GeneralSettings(model: model), title: "General", symbol: "gearshape")
        add(SearchSettings(model: model), title: "Search", symbol: "magnifyingglass")
        add(QuickAISettings(state: model.quickAI), title: "Quick AI", symbol: "sparkles")
        add(ClipboardSettings(model: model), title: "Clipboard", symbol: "clipboard")
        add(PluginSettings(model: model), title: "Plugins", symbol: "puzzlepiece.extension")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Not used")
    }

    private func add(_ pane: some View, title: String, symbol: String) {
        let controller = NSHostingController(rootView: pane)
        controller.sizingOptions = []
        controller.preferredContentSize = Self.size
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        addTabViewItem(item)
    }
}
