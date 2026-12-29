import AppKit
import SiftBridge
import SwiftUI

struct SearchView: View {
    private static let rowHeight: CGFloat = 44
    private static let headerHeight: CGFloat = 32
    private static let listPadding: CGFloat = 8

    static func height(rows: Int, headers: Int) -> CGFloat {
        guard rows > 0 else { return PanelSearchField.height }
        return PanelSearchField.height + CGFloat(rows) * rowHeight + CGFloat(headers) * headerHeight + listPadding * 2
    }

    @Bindable var model: SearchModel
    /// With whether to show the result in Finder instead of opening it.
    let onActivate: (Bool) -> Void
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true

    var body: some View {
        VStack(spacing: 0) {
            PanelSearchField(
                symbol: "magnifyingglass",
                prompt: searchesFiles ? "Search apps and files, or calculate" : "Search apps or calculate",
                text: $model.query
            )

            if !model.results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, result in
                        if let title = model.headers[index] {
                            GroupHeader(title: title, hasLine: index > 0)
                                .frame(height: Self.headerHeight)
                        }
                        ResultRow(
                            result: result, isSelected: index == model.selection,
                            isFavorite: result.id.map(model.favorites.contains) ?? false
                        )
                            .frame(height: Self.rowHeight)
                            .onTapGesture {
                                model.selection = index
                                onActivate(NSEvent.modifierFlags.contains(.command))
                            }
                    }
                }
                .padding(Self.listPadding)
            }
        }
        .panelBackground()
    }
}

private struct ResultRow: View {
    let result: SearchResult
    let isSelected: Bool
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            switch result {
            case .calculation(let value):
                Image(systemName: "equal.circle.fill")
                    .font(.system(size: 24))
                    .frame(width: 32)
                Text(value)
                Spacer()
                hint("Copy")
            case .app(let name, let path):
                IconView(source: .file(path))
                Text(name)
                Spacer()
                fileHint
            case .command(let name, let id):
                Image(systemName: BuiltInCommand(rawValue: id)?.symbol ?? "questionmark")
                    .font(.system(size: 20))
                    .frame(width: 32)
                Text(name)
                Spacer()
                hint("Open")
            case .setting(let name, let path):
                IconView(source: .settingsPage(path))
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                    Text("System Settings")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                hint("Open")
            case .folder(let name, let path), .file(let name, let path):
                IconView(source: .file(path))
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                    Text(folder(of: path))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
                Spacer()
                fileHint
            }
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Favorite")
            }
        }
        .font(.system(size: 16))
        .lineLimit(1)
        .panelRow(isSelected: isSelected)
    }

    /// Tells apart files that share a name.
    private func folder(of path: String) -> String {
        ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }

    private var fileHint: some View {
        HStack(spacing: 12) {
            hint("Show in Finder", keys: "⌘↩")
            hint("Open")
        }
        .fixedSize()  // Long names give way instead.
    }

    @ViewBuilder
    private func hint(_ action: String, keys: String = "↩") -> some View {
        if isSelected { KeyHint(action: action, keys: keys) }
    }
}
