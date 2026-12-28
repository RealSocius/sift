// Draws the app icon: a magnifying glass with one find in it.
// Run `swift scripts/make-icon.swift` after changing it.
import AppKit

let resources = "macos/Resources"
let iconset = NSTemporaryDirectory() + "Sift-\(UUID().uuidString).iconset"
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha
    )
}

/// Coordinates are for a 1024-point canvas with the origin at the bottom left.
func draw(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    // Thin shapes fade at small sizes.
    let isSmall = pixels <= 32

    // Apple's icon grid: an 824-point tile with room for its shadow.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: color(0x000000, 0.3))
    context.addPath(tile)
    context.setFillColor(color(0xBF2F2C))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0xF4654A), color(0xBF2F2C)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    context.restoreGState()

    let center = CGPoint(x: 470, y: 554)
    let radius: CGFloat = 204
    context.setStrokeColor(color(0xFFF8E8))

    // Handle
    context.setLineCap(.round)
    context.setLineWidth(isSmall ? 108 : 96)
    context.move(to: CGPoint(x: 628, y: 396))
    context.addLine(to: CGPoint(x: 740, y: 284))
    context.strokePath()

    // Rim
    context.setLineWidth(isSmall ? 80 : 68)
    context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

    // The find
    let find: CGFloat = isSmall ? 208 : 192
    context.setFillColor(color(0xFFC22E))
    context.fillEllipse(in: CGRect(x: center.x - find / 2, y: center.y - find / 2, width: find, height: find))

    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 2 ? "@2x" : ""
        try draw(pixels: points * factor).write(to: URL(fileURLWithPath: "\(iconset)/icon_\(points)x\(points)\(suffix).png"))
    }
}
try draw(pixels: 256).write(to: URL(fileURLWithPath: "docs/images/icon.png"))

let iconutil = try Process.run(
    URL(fileURLWithPath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset, "-o", "\(resources)/AppIcon.icns"]
)
iconutil.waitUntilExit()
try FileManager.default.removeItem(atPath: iconset)
exit(iconutil.terminationStatus)
