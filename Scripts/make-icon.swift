import AppKit
import Foundation

let output = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    : URL(fileURLWithPath: "AppIcon.iconset", isDirectory: true)

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let masterURL = root.appendingPathComponent("Resources/AppIcon.png")
let masterImage = NSImage(contentsOf: masterURL)

func drawIcon(size: Int) -> NSImage {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let rect = NSRect(x: 0, y: 0, width: size, height: size)

    if let masterImage {
        masterImage.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)
    } else {
        let inset = CGFloat(size) * 0.08
        let body = rect.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(roundedRect: body, xRadius: CGFloat(size) * 0.22, yRadius: CGFloat(size) * 0.22)
        NSColor(calibratedRed: 0.12, green: 0.55, blue: 0.38, alpha: 1).setFill()
        path.fill()

        let screen = body.insetBy(dx: CGFloat(size) * 0.16, dy: CGFloat(size) * 0.14)
        let screenPath = NSBezierPath(roundedRect: screen, xRadius: CGFloat(size) * 0.08, yRadius: CGFloat(size) * 0.08)
        NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.12, alpha: 1).setFill()
        screenPath.fill()

        let barHeight = CGFloat(size) * 0.035
        let bar = NSRect(x: screen.minX + screen.width * 0.28, y: screen.minY + screen.height * 0.08, width: screen.width * 0.44, height: barHeight)
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: bar, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: rect.size)
    image.addRepresentation(rep)
    return image
}

for (name, size) in sizes {
    let image = drawIcon(size: size)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("failed to render \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: output.appendingPathComponent(name))
}
