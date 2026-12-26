// Draws the app icon: a magnifying glass that is also a sieve, with one find.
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
    // Fine detail turns to mush at small sizes.
    let isSmall = pixels <= 32

    // Apple's icon grid: an 824-point tile with room for its shadow.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 24 * scale, color: color(0x000000, 0.3))
    context.addPath(tile)
    context.setFillColor(color(0x3B2FB8))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0x6A7BFF), color(0x3A2BB0)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    context.restoreGState()

    let center = CGPoint(x: 466, y: 558)
    let radius: CGFloat = 212
    let rim: CGFloat = isSmall ? 76 : 56

    // Handle
    let diagonal = CGFloat(0.5).squareRoot()
    context.setStrokeColor(color(0xFFFFFF))
    context.setLineCap(.round)
    context.setLineWidth(isSmall ? 96 : 80)
    let start = radius + 30
    context.move(to: CGPoint(x: center.x + start * diagonal, y: center.y - start * diagonal))
    context.addLine(to: CGPoint(x: 752, y: 272))
    context.strokePath()

    // Glass and mesh
    let lens = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    context.setFillColor(color(0x1E1670, 0.35))
    context.fillEllipse(in: lens)
    if !isSmall {
        context.saveGState()
        context.addEllipse(in: lens)
        context.clip()
        context.setStrokeColor(color(0xFFFFFF, 0.42))
        context.setLineWidth(14)
        for offset in stride(from: CGFloat(-135), through: 135, by: 90) {
            context.move(to: CGPoint(x: center.x + offset, y: lens.minY))
            context.addLine(to: CGPoint(x: center.x + offset, y: lens.maxY))
            context.move(to: CGPoint(x: lens.minX, y: center.y + offset))
            context.addLine(to: CGPoint(x: lens.maxX, y: center.y + offset))
        }
        context.strokePath()
        context.restoreGState()
    }

    // The find fills the middle hole of the mesh.
    let find: CGFloat = isSmall ? 170 : 104
    context.setFillColor(color(0xFFC93C))
    let spot = CGRect(x: center.x - find / 2, y: center.y - find / 2, width: find, height: find)
    context.addPath(CGPath(roundedRect: spot, cornerWidth: find * 0.26, cornerHeight: find * 0.26, transform: nil))
    context.fillPath()

    context.setStrokeColor(color(0xFFFFFF))
    context.setLineWidth(rim)
    context.strokeEllipse(in: lens)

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
