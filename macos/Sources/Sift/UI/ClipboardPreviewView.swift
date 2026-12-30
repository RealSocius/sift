import SwiftUI

/// The selected entry in full, with facts about it below.
struct ClipboardPreviewView: View {
    let preview: ClipboardPreview

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            facts
        }
    }

    @ViewBuilder
    private var content: some View {
        switch preview.content {
        case .text(let text):
            ScrollView {
                Text(text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .id(preview.id)  // Starts at the top again for each entry.
        case .image(let image):
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
                .accessibilityLabel("Copied image")
        }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Information")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
                .accessibilityAddTraits(.isHeader)
            ForEach(preview.facts) { fact in
                HStack {
                    Text(fact.title).foregroundStyle(.secondary)
                    Spacer()
                    Text(fact.value).lineLimit(1)
                }
                .font(.system(size: 12))
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}
