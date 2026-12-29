import SwiftUI

struct IconView: View {
    let source: IconSource

    var body: some View {
        Group {
            if let image = IconLoader.shared.icon(for: source).image {
                Image(nsImage: image).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: IconLoader.size, height: IconLoader.size)
    }
}
