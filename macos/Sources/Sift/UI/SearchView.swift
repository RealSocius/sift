import AppKit
import SiftBridge
import SwiftUI

struct SearchView: View {
    private static let listPadding: CGFloat = 8

    @Bindable var model: SearchModel
    @Bindable var answers: AnswerModel
    let onPerform: (SearchAction) -> Void
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true
    @AppStorage(QuickAISetting.key) private var hasQuickAI = true

    /// Small before the user types, then always the same, so that it stays still.
    static func height(for model: SearchModel, atMost maximum: CGFloat) -> CGFloat {
        guard model.isStart, model.selectedAction == nil else { return maximum }
        guard !model.results.isEmpty else { return PanelSearchField.height }
        let rows = CGFloat(model.results.count) * ResultRow.height + CGFloat(model.headers.count) * GroupHeader.height
        return min(PanelSearchField.height + rows + listPadding * 2 + PanelLayout.footerHeight, maximum)
    }

    var body: some View {
        VStack(spacing: 0) {
            // One field for both, so that it keeps the keyboard.
            PanelSearchField(
                symbol: answers.isOpen ? "sparkles" : "magnifyingglass", prompt: prompt,
                text: answers.isOpen ? $answers.draft : $model.query, isSearching: !answers.isOpen && model.isSearching
            )
            if answers.isOpen {
                AnswerView(model: answers)
                answerFooter
            } else if !model.isStart || !model.results.isEmpty {
                if model.results.isEmpty {
                    Text(model.isSearching ? "" : canAsk ? "No results. Press ⇥ to ask Claude." : "No results")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    list
                }
                footer
            }
        }
        .panelBackground()
        .onChange(of: model.query) { _, query in answers.queryChanged(query) }
        .overlay(alignment: .bottomTrailing) {
            if let selectedAction = model.selectedAction {
                ActionMenu(actions: model.actions, selection: selectedAction, onPerform: onPerform)
            }
        }
    }

    private var prompt: String {
        if answers.isOpen { return "Ask a follow-up" }
        return switch (searchesFiles, hasQuickAI) {
        case (true, true): "Search apps and files, calculate, or ask"
        case (true, false): "Search apps and files, or calculate"
        case (false, true): "Search apps, calculate, or ask"
        case (false, false): "Search apps or calculate"
        }
    }

    private var canAsk: Bool { hasQuickAI && AnswerModel.canAsk(model.query) }

    private var answerFooter: some View {
        PanelFooter {
            Text(answers.source)
        } keys: {
            KeyHint(action: "Back", keys: "esc")
            if !answers.draft.isEmpty {
                KeyHint(action: "Ask")
            } else if !answers.isAnswering, answers.turns.last?.answer.isEmpty == false {
                KeyHint(action: "Copy")
            }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, result in
                        // Together, so that scrolling to a row also shows its title.
                        VStack(spacing: 0) {
                            if let title = model.headers[index] { GroupHeader(title: title) }
                            ResultRow(
                                result: result, isSelected: index == model.selection,
                                isFavorite: result.id.map(model.favorites.contains) ?? false
                            )
                            .onTapGesture {
                                model.selection = index
                                onPerform(NSEvent.modifierFlags.contains(.command) ? .showInFinder : .open)
                            }
                        }
                    }
                }
                .padding(Self.listPadding)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selection) { _, selection in proxy.scrollTo(selection) }
        }
    }

    private var footer: some View {
        PanelFooter {
            Text(model.isIndexing ? "Reading your files. Until then, searching takes longer." : "Sift")
        } keys: {
            if canAsk { KeyHint(action: "Ask Claude", keys: "⇥") }
            if let selected = model.selectedResult {
                if let id = selected.id {
                    KeyHint(
                        action: model.favorites.contains(id) ? "Unfavorite" : "Favorite", keys: SearchAction.addFavorite.keys
                    )
                    KeyHint(action: "Actions", keys: "⌘K")
                }
                KeyHint(action: selected.actionTitle)
            }
        }
    }
}

private struct ResultRow: View {
    static let height: CGFloat = 40

    let result: SearchResult
    let isSelected: Bool
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 10) {
            icon
            Text(result.title).font(.system(size: 13, weight: .medium))
            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                    .layoutPriority(-1)  // The name matters more.
            }
            Spacer(minLength: 12)
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Favorite")
            }
            Text(result.kind)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(height: Self.height)
        .panelRow(isSelected: isSelected)
    }

    @ViewBuilder
    private var icon: some View {
        switch result {
        case .calculation: SymbolIcon(symbol: "equal", color: .orange)
        case .app(_, let path), .folder(_, let path), .file(_, let path): IconView(source: .file(path))
        case .setting(_, let path): IconView(source: .settingsPage(path))
        case .command(_, let id): SymbolIcon(symbol: BuiltInCommand(rawValue: id)?.symbol ?? "questionmark", color: .red)
        }
    }

    /// Tells apart results that share a name.
    private var detail: String? {
        switch result {
        case .calculation, .app, .command, .setting: nil
        case .folder(_, let path), .file(_, let path):
            ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        }
    }
}

private extension SearchResult {
    var title: String {
        switch self {
        case .calculation(let value): value
        case .app(let name, _), .command(let name, _), .setting(let name, _), .folder(let name, _), .file(let name, _): name
        }
    }

    var kind: String {
        switch self {
        case .calculation: "Result"
        case .app: "App"
        case .command: "Command"
        case .setting: "System Settings"
        case .folder: "Folder"
        case .file: "File"
        }
    }

    /// What Return does.
    var actionTitle: String {
        switch self {
        case .calculation: "Copy"
        case .app, .command, .setting, .folder, .file: "Open"
        }
    }
}
