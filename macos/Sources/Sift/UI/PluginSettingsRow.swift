import SwiftUI

/// A plugin the user has, with what can be done with it.
struct PluginSettingsRow: View {
    let plugin: InstalledPlugin
    @Bindable var installer: PluginInstaller

    var body: some View {
        HStack {
            PluginSettingsLabel(
                title: plugin.name, detail: plugin.commandNames.joined(separator: ", "),
                problem: installer.problems[plugin.id] ?? plugin.problem
            )
            Spacer()
            if let update = installer.updates[plugin.id] {
                Button("Update…") { installer.proposal = update }
            }
            Button("Remove…") { installer.removal = plugin.id }
                .confirmationDialog("Remove \(plugin.name)?", isPresented: isRemoving) {
                    Button("Move to Trash", role: .destructive) { installer.remove(plugin) }
                } message: {
                    Text("The plugin and the data it keeps in Sift’s folder go to the Trash.")
                }
        }
        .disabled(installer.activity == .applying)
    }

    private var isRemoving: Binding<Bool> {
        Binding { installer.removal == plugin.id } set: { if !$0 { installer.removal = nil } }
    }
}

/// Looks like the label of other settings, but leaves the controls in place
/// when the text is long, such as a problem.
struct PluginSettingsLabel: View {
    let title: String
    let detail: String
    let problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
            Text(verbatim: problem ?? detail)
                .font(.subheadline)
                .foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
