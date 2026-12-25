#!/usr/bin/env swift
import AppKit

let W: CGFloat = 1280, H: CGFloat = 640
let outURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .deletingLastPathComponent()
    .appendingPathComponent("docs/social-preview.png")
let shotURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .deletingLastPathComponent()
    .appendingPathComponent("docs/screenshots/equalizer.png")

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func ink(_ hex: UInt32) -> NSColor {
    NSColor(deviceRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let ground = ink(0x0A0908), paper = ink(0xEFECE6)
ground.setFill()
NSRect(x: 0, y: 0, width: W, height: H).fill()

let inks: [UInt32] = [0xFF8A3D, 0xF7CB2C, 0x7FBA3E, 0x3FEBBE, 0x0AB2C6, 0xB18FFF, 0xFF7EB3]
let step = W / CGFloat(inks.count)
for (i, hex) in inks.enumerated() {
    ink(hex).setFill()
    NSRect(x: CGFloat(i) * step, y: 0, width: step.rounded(.up), height: 16).fill()
}

guard let icon = NSImage(contentsOfFile: "AppIcon.icns") else { exit(1) }
icon.draw(in: NSRect(x: 72, y: H - 72 - 120, width: 120, height: 120))

func draw(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight,
          _ color: NSColor, at p: NSPoint, tracking: CGFloat = 0) {
    var attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
    ]
    if tracking != 0 { attrs[.kern] = tracking }
    s.draw(at: p, withAttributes: attrs)
}

draw("Qudelix for macOS", 62, .bold, paper, at: NSPoint(x: 84, y: H - 246))
draw("Configure the Qudelix 5K from your menu bar",
     27, .regular, paper, at: NSPoint(x: 86, y: H - 296))

let bullets = [
    "Parametric EQ with a live response curve",
    "20 presets · AutoEq import for 6,000+ headphones",
    "Native, no browser — free and open source",
]
for (i, b) in bullets.enumerated() {
    let y = H - 372 - CGFloat(i) * 39
    paper.setFill()
    NSRect(x: 88, y: y + 8, width: 8, height: 8).fill()
    draw(b, 22, .medium, paper, at: NSPoint(x: 110, y: y))
}

draw("github.com/FrankieMa77/qudelix", 19, .medium,
     paper, at: NSPoint(x: 86, y: 52))

if let shot = NSImage(contentsOf: shotURL) {
    let targetH: CGFloat = 560
    let scale = targetH / shot.size.height
    let targetW = shot.size.width * scale
    let rect = NSRect(x: W - targetW - 76, y: (H - targetH) / 2, width: targetW, height: targetH)

    shot.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    ink(0x3A342D).setStroke()
    NSBezierPath(rect: rect).stroke()
}

NSGraphicsContext.restoreGraphicsState()

if let png = rep.representation(using: .png, properties: [:]) {
    try? FileManager.default.createDirectory(
        at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? png.write(to: outURL)
    print("wrote \(outURL.path) (\(Int(W))×\(Int(H)))")
}
