import SwiftUI

/// A glow that runs along the edge below a panel's header while something loads.
struct LoadingBorder: View {
    private static let height: CGFloat = 2
    private static let secondsPerRun = 1.4
    private static let glowWidth = 0.5

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        TimelineView(.animation) { timeline in
            // Follows the clock, so that it doesn't start over with every typed letter.
            let progress = (timeline.date.timeIntervalSinceReferenceDate / Self.secondsPerRun).truncatingRemainder(dividingBy: 1)
            let pulse = sin(progress * .pi)
            if reducesMotion {
                Color.accentColor.opacity(0.3 + 0.5 * pulse)
            } else {
                glow(at: progress).opacity(0.5 + 0.5 * pulse)
            }
        }
        .frame(height: Self.height)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("Loading")
        // Most searches are done before it would show.
        .transition(.asymmetric(
            insertion: .opacity.animation(.easeIn(duration: 0.1).delay(0.15)), removal: .identity
        ))
    }

    /// Starts and ends outside of the panel.
    private func glow(at progress: Double) -> LinearGradient {
        let end = progress * (1 + Self.glowWidth)
        return LinearGradient(
            colors: [.clear, .accentColor, .clear],
            startPoint: UnitPoint(x: end - Self.glowWidth, y: 0.5),
            endPoint: UnitPoint(x: end, y: 0.5)
        )
    }
}
