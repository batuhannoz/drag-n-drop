import AppKit
import Foundation

// Generates Resources/dmg-background.png (1320x880, 2x Retina for a 660x440 DMG window).
// Run with: swift Tools/GenerateDMGBackground.swift

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let resources = root.appendingPathComponent("Resources", isDirectory: true)
try fileManager.createDirectory(at: resources, withIntermediateDirectories: true)

let width = 660
let height = 440
let scale = 2
let pixelWidth = width * scale
let pixelHeight = height * scale

guard
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )
else {
    fputs("Failed to create bitmap representation.\n", stderr)
    exit(1)
}

rep.size = NSSize(width: width, height: height)

guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context.\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

// Background
NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

// Centered right-pointing arrow aligned with icon centers (y = 170 from top -> 270 from bottom)
let centerY: CGFloat = 270
let shaftHalfHeight: CGFloat = 10
let headHalfHeight: CGFloat = 30
let shaftStartX: CGFloat = 232
let shaftEndX: CGFloat = 362
let tipX: CGFloat = 428

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: shaftStartX, y: centerY + shaftHalfHeight))
arrow.line(to: NSPoint(x: shaftEndX, y: centerY + shaftHalfHeight))
arrow.line(to: NSPoint(x: shaftEndX, y: centerY + headHalfHeight))
arrow.line(to: NSPoint(x: tipX, y: centerY))
arrow.line(to: NSPoint(x: shaftEndX, y: centerY - headHalfHeight))
arrow.line(to: NSPoint(x: shaftEndX, y: centerY - shaftHalfHeight))
arrow.line(to: NSPoint(x: shaftStartX, y: centerY - shaftHalfHeight))
arrow.close()

NSColor(srgbRed: 0.23, green: 0.24, blue: 0.28, alpha: 1).setFill()
arrow.fill()

// Instructions below the icons
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center

let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
    .foregroundColor: NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1),
    .paragraphStyle: paragraph,
]

let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13.5, weight: .regular),
    .foregroundColor: NSColor(srgbRed: 0.43, green: 0.43, blue: 0.45, alpha: 1),
    .paragraphStyle: paragraph,
]

let title = NSString(string: "Drag Raf.app to the Applications folder")
title.draw(
    in: NSRect(x: 40, y: 118, width: CGFloat(width - 80), height: 30),
    withAttributes: titleAttributes
)

let subtitle = NSString(string: "Then launch Raf from your Applications folder")
subtitle.draw(
    in: NSRect(x: 40, y: 90, width: CGFloat(width - 80), height: 22),
    withAttributes: subtitleAttributes
)

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG.\n", stderr)
    exit(1)
}

let outputURL = resources.appendingPathComponent("dmg-background.png")
try pngData.write(to: outputURL)
print("Generated \(outputURL.path)")
