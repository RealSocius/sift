import SwiftUI

struct IconView: View {
    private static let size: CGFloat = 26

    let source: IconSource

    var body: some View {
        Group {
            if let image = IconLoader.shared.icon(for: source).image {
                Image(nsImage: image).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: Self.size, height: Self.size)
    }
}
