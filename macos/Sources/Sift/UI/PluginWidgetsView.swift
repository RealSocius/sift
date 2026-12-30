import SwiftUI

/// What plugins show above the favorites, beside each other.
struct PluginWidgetsView: View {
    static let height: CGFloat = 84
    private static let spacing: CGFloat = 8

    let model: PluginWidgetsModel

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(model.shown) { widget in
                PluginWidgetCard(
                    widget: widget, isLive: model.state == .visible, isSelected: widget.id == model.selected?.id,
                    // The lines need the space more.
                    maxButtons: [5, 3, 1][min(model.shown.count, 3) - 1]
                ) { action in
                    model.select(widget)
                    if let action { model.perform(action) } else { model.perform(at: 0) }
                }
            }
        }
        .frame(height: Self.height)
        .padding(.horizontal, PanelLayout.listInset)
    }
}

private struct PluginWidgetCard: View {
    private static let maxLines = 3

    let widget: PluginWidgetModel
    let isLive: Bool
    let isSelected: Bool
    let maxButtons: Int
    /// Without an action, does what Return would.
    let onPerform: (PluginAction?) -> Void

    var body: some View {
        HStack(spacing: 12) {
            switch widget.content {
            case .card(let card):
                if let image = card.image {
                    PluginImageView(image: image, size: 60, symbol: widget.command.symbol)
                }
                lines(card.lines)
                buttons
            case .problem(let problem):
                VStack(alignment: .leading, spacing: 4) {
                    Text(widget.command.pluginName).font(.system(size: 14, weight: .medium))
                    Text(problem).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(problem)
            case nil:
                EmptyView()
            }
        }
        .padding(.horizontal, PanelLayout.rowInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            isSelected ? Color.accentColor.opacity(0.22) : .primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: PanelLayout.rowCornerRadius)
        )
        .contentShape(Rectangle())
        .onTapGesture { onPerform(nil) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(widget.command.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func lines(_ lines: [PluginList.Line]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines.prefix(Self.maxLines).enumerated()), id: \.offset) { index, line in
                PluginLineView(line: line, isLive: isLive)
                    .font(.system(size: index == 0 ? 14 : 12, weight: index == 0 ? .medium : .regular))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(Array(widget.actions.filter { $0.icon != nil }.prefix(maxButtons).enumerated()), id: \.offset) { _, action in
                PanelButton(symbol: action.icon ?? "", label: action.title) { onPerform(action) }
            }
        }
    }
}
