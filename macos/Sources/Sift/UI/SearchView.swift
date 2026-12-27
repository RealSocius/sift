import AppKit
import SiftBridge
import SwiftUI

struct SearchView: View {
    static let width: CGFloat = 640
    private static let fieldHeight: CGFloat = 60
    private static let rowHeight: CGFloat = 44
    private static let headerHeight: CGFloat = 32
    private static let listPadding: CGFloat = 8

    static func height(rows: Int, headers: Int) -> CGFloat {
        guard rows > 0 else { return fieldHeight }
        return fieldHeight + CGFloat(rows) * rowHeight + CGFloat(headers) * headerHeight + listPadding * 2
    }

    @Bindable var model: SearchModel
    /// With whether to show the result in Finder instead of opening it.
    let onActivate: (Bool) -> Void
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(searchesFiles ? "Search apps and files, or calculate" : "Search apps or calculate", text: $model.query)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .focused($isFieldFocused)
            }
            .font(.system(size: 22))
            .padding(.horizontal, 18)
            .frame(height: Self.fieldHeight)

            if !model.results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, result in
                        if let title = model.headers[index] {
                            GroupHeader(title: title, hasLine: index > 0)
                                .frame(height: Self.headerHeight)
                        }
                        ResultRow(result: result, isSelected: index == model.selection)
                            .frame(height: Self.rowHeight)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.selection = index
                                onActivate(NSEvent.modifierFlags.contains(.command))
                            }
                    }
                }
                .padding(Self.listPadding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .onAppear { isFieldFocused = true }
    }
}

private struct GroupHeader: View {
    let title: String
    let hasLine: Bool

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                if hasLine { Divider() }
            }
            .padding(.top, 6)  // Keeps the line off a selected row.
            .padding(.horizontal, 10)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ResultRow: View {
    let result: SearchResult
    let isSelected: Bool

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
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .frame(width: 32, height: 32)
                Text(name)
                Spacer()
                fileHint
            case .setting(let name, let path):
                Image(nsImage: SettingsPages.icon(path))
                    .resizable()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                    Text("System Settings")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                hint("Open")
            case .folder(let name, let path), .file(let name, let path):
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .frame(width: 32, height: 32)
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
        }
        .font(.system(size: 16))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(
            isSelected ? Color.accentColor.opacity(0.25) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
        if isSelected {
            Text("\(action) \(keys)").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}
