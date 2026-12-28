import SwiftUI

/// The title above a group of rows.
struct GroupHeader: View {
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
