import AppKit
import SiftBridge
import SwiftUI

struct ClipboardView: View {
    private static let listWidth: CGFloat = 290

    @Bindable var model: ClipboardModel
    /// With whether to copy the entry instead of pasting it.
    let onActivate: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelSearchField(symbol: "clipboard", prompt: "Search what you copied", text: $model.query)
            Divider()
            if model.entries.isEmpty {
                Group {
                    if model.isBlocked {
                        blockedNote
                    } else {
                        Text(model.query.isEmpty ? "What you copy appears here." : "No matches")
                    }
                }
                .foregroundStyle(.secondary)
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    list.frame(width: Self.listWidth)
                    Divider()
                    preview
                }
                Divider()
                actions
            }
        }
        .panelBackground()
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.entries.enumerated()), id: \.element.id) { index, entry in
                        if let day = model.headers[index] {
                            GroupHeader(title: day, hasLine: false).frame(height: 28)
                        }
                        ClipboardRow(summary: entry.summary, isSelected: index == model.selection)
                            .onTapGesture { model.select(index) }
                            .simultaneousGesture(TapGesture(count: 2).onEnded {
                                onActivate(NSEvent.modifierFlags.contains(.command))
                            })
                    }
                }
                .padding(8)
            }
            .onChange(of: model.selection) { _, selection in
                guard model.entries.indices.contains(selection) else { return }
                proxy.scrollTo(model.entries[selection].id)
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let preview = model.preview {
            ClipboardPreviewView(preview: preview)
        } else {
            Text("No preview")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var blockedNote: some View {
        Text("macOS blocks new entries. [Allow access…](\(ClipboardSetting.systemSettings))")
    }

    private var actions: some View {
        HStack(spacing: 16) {
            Group {
                if model.isBlocked { blockedNote } else { Text("Clipboard History") }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer()
            KeyHint(action: "Remove", keys: "⌃X")
            if model.canPaste {
                KeyHint(action: "Copy", keys: "⌘↩")
                KeyHint(action: model.activeApp.map { "Paste to \($0)" } ?? "Paste")
            } else {
                KeyHint(action: "Copy")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 38)
    }
}

private struct ClipboardRow: View {
    let summary: ClipboardSummary
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .frame(height: 34)
        .panelRow(isSelected: isSelected)
    }

    private var symbol: String {
        switch summary {
        case .text: "doc.text"
        case .image: "photo"
        }
    }

    /// Text on one line, whatever it contains.
    private var title: String {
        switch summary {
        case .text(let start): start.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        case .image(let width, let height): "Image (\(width) × \(height))"
        }
    }
}
