import SwiftUI

/// Shows what a plugin or its new version would run, and asks for agreement.
struct PluginProposalView: View {
    private static let width: CGFloat = 500

    let proposal: PluginProposal
    let installer: PluginInstaller

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.headline)
                if case .installation(let address, _) = proposal.kind {
                    Text(verbatim: address).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Text("It can do anything you can, such as read your files and go online. Sift can’t check whether it is safe.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            commands
            if case .update(let changes) = proposal.kind { changesView(changes) }
            HStack {
                Text(verbatim: "Version \(proposal.commit.prefix(7))").foregroundStyle(.secondary)
                Spacer()
                if case .installation(_, let download) = proposal.kind {
                    Button("Show Files") { NSWorkspace.shared.activateFileViewerSelecting([download]) }
                }
                Button("Cancel", role: .cancel) { installer.decline() }.keyboardShortcut(.cancelAction)
                // Not on Return, which the user may still be pressing from the address.
                Button(isUpdate ? "Update" : "Add") { installer.accept() }
            }
        }
        .padding(20)
        .frame(width: Self.width)
    }

    private var isUpdate: Bool {
        if case .update = proposal.kind { true } else { false }
    }

    private var title: String {
        isUpdate ? "Update “\(proposal.name)”?" : "Add “\(proposal.name)”?"
    }

    private var commands: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(proposal.commands) { command in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(verbatim: command.name)
                            if let change = command.change {
                                Text(change == .new ? "New" : "Changed").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Text(verbatim: command.run)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .frame(maxHeight: isUpdate ? 110 : 220)
        .fixedSize(horizontal: false, vertical: true)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func changesView(_ changes: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What changed")
            LogView(text: changes, followsEnd: false)
                .frame(height: 220)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
