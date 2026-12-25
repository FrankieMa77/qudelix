#!/usr/bin/env swift
import AppKit

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = outDir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let inks: [UInt32] = [0xFF8A3D, 0xF7CB2C, 0x7FBA3E, 0x3FEBBE, 0x0AB2C6, 0xB18FFF, 0xFF7EB3]

func paint(_ context: CGContext) {
    context.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                           cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.setFillColor(color(0x0A0908))
    context.fillPath()

    let center = CGPoint(x: 512, y: 480)
    let radius: CGFloat = 258, band: CGFloat = 96
    for (i, ink) in inks.enumerated() {
        let from = CGFloat.pi * (1 - CGFloat(i) / CGFloat(inks.count))
        let to = CGFloat.pi * (1 - CGFloat(i + 1) / CGFloat(inks.count))
        context.beginPath()
        context.addArc(center: center, radius: radius + band / 2, startAngle: from, endAngle: to, clockwise: true)
        context.addArc(center: center, radius: radius - band / 2, startAngle: to, endAngle: from, clockwise: false)
        context.closePath()
        context.setFillColor(color(ink))
        context.fillPath()
    }
    for (side, ink) in [(CGFloat(-1), inks[0]), (1, inks[6])] {
        context.setFillColor(color(ink))
        context.fill(CGRect(x: center.x + side * radius - band / 2, y: center.y - 60, width: band, height: 61))
        context.setFillColor(color(0xEFECE6))
        context.addPath(CGPath(roundedRect: CGRect(x: center.x + side * 234 - 92, y: 240, width: 184, height: 260),
                               cornerWidth: 92, cornerHeight: 92, transform: nil))
        context.fillPath()
    }
}

func render(_ px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
    context.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    paint(context)
    return rep.representation(using: .png, properties: [:])
}

let names: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]

var cache: [Int: Data] = [:]
for px in sizes { cache[px] = render(px) }
for (px, name) in names {
    guard let data = cache[px] else { continue }
    try data.write(to: iconset.appendingPathComponent(name))
}

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", outDir.appendingPathComponent("AppIcon.icns").path]
try p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "wrote AppIcon.icns" : "iconutil failed (\(p.terminationStatus))")
