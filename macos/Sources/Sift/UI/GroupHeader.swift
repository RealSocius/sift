import SwiftUI

/// The title above a group of rows.
struct GroupHeader: View {
    static let height: CGFloat = 30

    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.height)
            .padding(.horizontal, PanelLayout.rowInset)
            .accessibilityAddTraits(.isHeader)
    }
}

extension [String?] {
    /// Titles by the index of the first row of each group, for the group of every row.
    var groupStarts: [Int: String] {
        var starts: [Int: String] = [:]
        for (index, title) in enumerated() where index == 0 || self[index - 1] != title {
            starts[index] = title
        }
        return starts
    }
}
