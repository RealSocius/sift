import SwiftUI

/// The current page of a plugin, with a bar for messages and keys below.
struct PluginView: View {
    let model: PluginModel
    let onBack: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let page = model.page {
                // A new page starts at the top, with the keyboard in its first field.
                PluginPageView(
                    page: page, onBack: onBack, onClose: onClose,
                    onPerform: { if let action = $0 { model.perform(action) } else { model.perform(at: 0) } }
                )
                .id(page.id)
                PluginStatusBar(model: model, page: page)
            }
        }
        .panelBackground()
        .overlay(alignment: .bottomTrailing) { overlay }
    }

    @ViewBuilder
    private var overlay: some View {
        switch model.overlay {
        case .actions(_, let selection):
            ActionMenu(entries: model.currentActions.menuEntries, selection: selection) { model.perform(at: $0) }
        case .confirmation(let action):
            PluginConfirmation(action: action)
        case nil:
            EmptyView()
        }
    }
}

extension [PluginAction] {
    var menuEntries: [ActionMenu.Entry] {
        enumerated().map { index, action in
            let standardKeys = ["↩", "⌘↩"]
            let keys = action.shortcut?.label ?? (index < standardKeys.count ? standardKeys[index] : nil)
            return ActionMenu.Entry(title: action.title, keys: keys)
        }
    }
}

private struct PluginPageView: View {
    let page: PluginPage
    let onBack: () -> Void
    let onClose: () -> Void
    let onPerform: (PluginAction?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if case .list(let model) = page.content {
                PluginListView(model: model, symbol: page.call.command.symbol, onBack: onBack, onPerform: onPerform)
            } else {
                header
                other
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 12) {
            PanelButton(symbol: "chevron.left", label: "Back", onPress: onBack)
            Text(page.title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Spacer()
            PanelButton(symbol: "xmark", label: "Close", onPress: onClose)
        }
        .padding(.horizontal, PanelLayout.contentInset)
        .frame(height: PanelSearchField.height)
        .overlay(alignment: .bottom) {
            if page.isLoading, page.content == nil { LoadingBorder() }
        }
    }

    @ViewBuilder
    private var other: some View {
        switch page.content {
        case .form(let model): PluginFormView(model: model)
        case .text(let text): LogView(text: text.text)
        case .list, nil: placeholder
        }
    }

    private var placeholder: some View {
        Text(page.errorMessage ?? (page.isLoading ? "Loading…" : ""))
            .foregroundStyle(page.errorMessage == nil ? Color.secondary : .red)
            .textSelection(.enabled)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PluginMessageView: View {
    let message: PluginMessage

    var body: some View {
        Label(message.text, systemImage: message.style == .success ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(message.style == .success ? .green : .red)
    }
}

private struct PluginStatusBar: View {
    let model: PluginModel
    let page: PluginPage

    var body: some View {
        PanelFooter {
            status.help(model.message?.text ?? page.errorMessage ?? "")
        } keys: {
            keys
        }
    }

    @ViewBuilder
    private var status: some View {
        if let title = model.runningTitle {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("\(title)…")
            }
        } else if let message = model.message {
            PluginMessageView(message: message)
        } else if let errorMessage = page.errorMessage, page.content != nil {
            Label(errorMessage, systemImage: "xmark.circle.fill").foregroundStyle(.red)
        } else if page.isBusy {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(page.title)
            }
        } else {
            HStack(spacing: 6) {
                PluginIcon(command: page.call.command)
                Text(page.call.command.name)
            }
        }
    }

    @ViewBuilder
    private var keys: some View {
        if case .form(let form) = page.content {
            KeyHint(action: form.form.submit.title, keys: "⌘↩")
        } else if let first = page.actions.first {
            KeyHint(action: first.title)
            KeyHint(action: "Actions", keys: "⌘K")
        }
    }
}
