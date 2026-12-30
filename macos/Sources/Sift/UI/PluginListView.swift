import SwiftUI

struct PluginListView: View {
    @Bindable var model: PluginListModel
    let onBack: () -> Void
    /// With the position of the action.
    let onPerform: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelSearchField(onBack: onBack, prompt: model.list.placeholder ?? "Search", text: $model.query)
            if model.items.isEmpty {
                Text(model.query.isEmpty ? model.list.emptyText ?? "Nothing here" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
        }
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
                            PluginRow(lines: item.lines, isSelected: index == model.selection)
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
    let lines: [PluginList.Line]
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(spacing: 10) {
                    parts(line.left ?? [])
                    Spacer(minLength: 0)
                    parts(line.right ?? [])
                }
                .font(.system(size: index == 0 ? 15 : 13, weight: index == 0 ? .medium : .regular))
            }
        }
        .lineLimit(1)
        .padding(.vertical, 8)
        .panelRow(isSelected: isSelected)
    }

    private func parts(_ parts: [PluginList.Part]) -> some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            PluginPartView(part: part)
        }
    }
}

private struct PluginPartView: View {
    let part: PluginList.Part

    var body: some View {
        HStack(spacing: 4) {
            if let icon = part.icon {
                Image(systemName: icon).symbolRenderingMode(.monochrome).foregroundStyle(color)
            }
            if let text = part.text {
                // The icon has the color already; more of it makes a list restless.
                Text(text).foregroundStyle(part.icon == nil ? color : .secondary)
            }
            if let tag = part.tag {
                Text(tag)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .foregroundStyle(color)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    .fixedSize()  // Text gives way instead.
            }
        }
    }

    private var color: Color {
        switch part.color {
        case .primary, nil: .primary
        case .secondary: .secondary
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        }
    }
}
