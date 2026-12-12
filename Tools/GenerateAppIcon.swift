import AppKit
import Foundation

// Generates Resources/AppIcon.icns using AppKit drawing.
// Run with: swift Tools/GenerateAppIcon.swift

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let resources = root.appendingPathComponent("Resources", isDirectory: true)
let iconset = resources.appendingPathComponent("AppIcon.iconset", isDirectory: true)

try? fileManager.removeItem(at: iconset)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

func drawIcon(size: Int) -> Data? {
    guard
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
        )
    else {
        return nil
    }

    rep.size = NSSize(width: size, height: size)

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let canvas = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = CGFloat(size) * 0.075
    let tile = canvas.insetBy(dx: inset, dy: inset)
    let radius = tile.width * 0.225
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(srgbRed: 0.36, green: 0.66, blue: 1.0, alpha: 1),
        ending: NSColor(srgbRed: 0.03, green: 0.36, blue: 0.92, alpha: 1)
    )
    gradient?.draw(in: tilePath, angle: -90)

    // A soft highlight along the top edge gives the tile depth.
    let highlight = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    highlight.lineWidth = max(1, CGFloat(size) * 0.012)
    highlight.stroke()

    if let symbol = NSImage(
        systemSymbolName: "tray.full.fill",
        accessibilityDescription: nil
    )?.withSymbolConfiguration(
        NSImage.SymbolConfiguration(paletteColors: [.white])
            .applying(NSImage.SymbolConfiguration(pointSize: CGFloat(size) * 0.44, weight: .medium))
    ) {
        let symbolSize = symbol.size
        let target = NSRect(
            x: (CGFloat(size) - symbolSize.width) / 2,
            y: (CGFloat(size) - symbolSize.height) / 2,
            width: symbolSize.width,
            height: symbolSize.height
        )
        symbol.draw(in: target)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let variants: [(name: String, size: Int)] = [
    ("icon_16x16", 16),
    ("icon_16x16@2x", 32),
    ("icon_32x32", 32),
    ("icon_32x32@2x", 64),
    ("icon_128x128", 128),
    ("icon_128x128@2x", 256),
    ("icon_256x256", 256),
    ("icon_256x256@2x", 512),
    ("icon_512x512", 512),
    ("icon_512x512@2x", 1024),
]

for variant in variants {
    guard let data = drawIcon(size: variant.size) else {
        fatalError("Could not draw \(variant.name)")
    }
    try data.write(to: iconset.appendingPathComponent("\(variant.name).png"))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = [
    "-c", "icns",
    iconset.path,
    "-o", resources.appendingPathComponent("AppIcon.icns").path,
]
try process.run()
process.waitUntilExit()

if process.terminationStatus == 0 {
    try? fileManager.removeItem(at: iconset)
    print("Created Resources/AppIcon.icns")
} else {
    fatalError("iconutil failed with status \(process.terminationStatus)")
}
