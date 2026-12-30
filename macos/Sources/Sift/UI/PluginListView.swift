import SwiftUI

struct PluginListView: View {
    @Bindable var model: PluginListModel
    let symbol: String
    let onBack: () -> Void
    /// With the position of the action.
    let onPerform: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelSearchField(onBack: onBack, prompt: model.list.placeholder ?? "Search", text: $model.query)
            if model.items.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
    }

    private var emptyText: String {
        if model.isSearching { return "Searching…" }
        return model.query.isEmpty ? model.list.emptyText ?? "Nothing here" : "No matches"
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        VStack(spacing: 0) {
                            if let title = model.headers[index] {
                                GroupHeader(title: title)
                            }
                            PluginRow(item: item, symbol: symbol, isSelected: index == model.selection)
                                .onTapGesture { model.selection = index }
                                .simultaneousGesture(TapGesture(count: 2).onEnded { onPerform(0) })
                        }
                    }
                }
                .padding(.horizontal, PanelLayout.listInset)
            }
            .scrollIndicators(.never)
            .fadingBottomEdge()
            .onChange(of: model.selection) { _, selection in
                guard model.items.indices.contains(selection) else { return }
                proxy.scrollTo(model.items[selection].id)
            }
        }
    }
}

private struct PluginRow: View {
    let item: PluginList.Item
    /// Shown if the item has a picture that can't be read.
    let symbol: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let image = item.image { PluginImageView(image: image, size: 40, symbol: symbol) }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(item.lines.enumerated()), id: \.offset) { index, line in
                    PluginLineView(line: line)
                        .font(.system(size: index == 0 ? 15 : 13, weight: index == 0 ? .medium : .regular))
                }
            }
        }
        .lineLimit(1)
        .padding(.vertical, 8)
        .panelRow(isSelected: isSelected)
    }
}
