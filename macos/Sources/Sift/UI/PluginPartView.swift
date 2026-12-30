import SwiftUI

/// What a plugin shows in one line.
struct PluginLineView: View {
    let line: PluginList.Line
    /// False while nobody can see it.
    var isLive = true

    var body: some View {
        HStack(spacing: 10) {
            parts(line.left ?? [])
            // A progress bar takes the space itself.
            if !hasProgress { Spacer(minLength: 0) }
            parts(line.right ?? [])
        }
    }

    private var hasProgress: Bool {
        ((line.left ?? []) + (line.right ?? [])).contains { $0.progress != nil }
    }

    private func parts(_ parts: [PluginList.Part]) -> some View {
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
            PluginPartView(part: part, isLive: isLive)
        }
    }
}

private struct PluginPartView: View {
    let part: PluginList.Part
    let isLive: Bool

    var body: some View {
        HStack(spacing: 4) {
            if let icon = part.icon {
                Image(systemName: icon).symbolRenderingMode(.monochrome).foregroundStyle(color)
            }
            if let text = part.text {
                // The icon has the color already; more of it makes a list restless.
                Text(text).foregroundStyle(part.icon == nil ? color : .secondary)
            }
            if let progress = part.progress {
                PluginProgressView(progress: progress, color: color, isLive: isLive)
            }
            if let tag = part.tag {
                Text(tag)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .foregroundStyle(color)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    .fixedSize()  // Text gives way instead.
            }
        }
    }

    private var color: Color {
        switch part.color {
        case .primary, nil: .primary
        case .secondary: .secondary
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        }
    }
}

private struct PluginProgressView: View {
    let progress: PluginProgress
    let color: Color
    let isLive: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !isLive || !progress.isRunning)) { content(at: $0.date) }
    }

    private func content(at date: Date) -> some View {
        HStack(spacing: 8) {
            GeometryReader { area in
                Capsule().fill(.primary.opacity(0.12)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: area.size.width * progress.fraction(at: date))
                }
            }
            .frame(height: 4)
            if let times = progress.times(at: date) {
                Text(times)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(progress.times(at: date) ?? progress.fraction(at: date).formatted(.percent.precision(.fractionLength(0))))
    }
}

/// The picture beside the lines.
struct PluginImageView: View {
    let image: PluginImage
    let size: CGFloat
    /// Shown if there is no picture.
    let symbol: String

    var body: some View {
        Group {
            if let image = image.image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(.primary.opacity(0.08))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
