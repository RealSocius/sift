import AppKit
import SwiftUI

/// The background of a panel: glass where macOS has it, a blur before that.
/// SwiftUI's own materials turn flat and gray here, because Sift is never the
/// active app while a panel is open.
struct PanelMaterial: View {
    static let cornerRadius: CGFloat = 26

    var body: some View {
        if #available(macOS 26, *) {
            PanelGlass().overlay { PanelGlass.tint.clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius)) }
        } else {
            PanelBlur().overlay { PanelBlur.tint.clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius)) }
        }
    }
}

@available(macOS 26, *)
private struct PanelGlass: NSViewRepresentable {
    /// Keeps text readable over any window, and still lets its colors through.
    /// The tint of the glass itself is too weak for that.
    static let tint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.08, alpha: 0.62)
            : NSColor(white: 1, alpha: 0.62)
    })

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.cornerRadius = PanelMaterial.cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}

private struct PanelBlur: NSViewRepresentable {
    private static let cornerRadius = PanelMaterial.cornerRadius

    /// Lets only a hint of the blur through. Otherwise a light panel over a dark
    /// window turns muddy, and the other way around.
    static let tint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.11, alpha: 0.92)
            : NSColor(white: 0.985, alpha: 0.96)
    })

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.roundedMask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// Clipping the view would leave the blur behind it with square corners.
    private static let roundedMask: NSImage = {
        let side = cornerRadius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { area in
            NSBezierPath(roundedRect: area, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        mask.resizingMode = .stretch
        return mask
    }()
}
