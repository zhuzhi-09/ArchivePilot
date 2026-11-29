import AppKit
import Foundation

// 用法: swift make_icon.swift <输出.iconset 目录>
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(_ size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high

    let inset = s * 0.055
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.34, green: 0.40, blue: 0.95, alpha: 1),
        NSColor(srgbRed: 0.18, green: 0.71, blue: 0.87, alpha: 1)
    ])
    gradient?.draw(in: path, angle: -55)

    // 顶部高光
    NSColor.white.withAlphaComponent(0.10).setFill()
    NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2),
                 xRadius: radius, yRadius: radius).fill()

    if let symbol = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: nil),
       let configured = symbol.withSymbolConfiguration(.init(pointSize: s * 0.42, weight: .regular)) {
        let ratio = configured.size.height / max(configured.size.width, 1)
        let width = s * 0.50
        let height = width * ratio
        let box = NSRect(x: (s - width) / 2, y: (s - height) / 2, width: width, height: height)
        let white = NSImage(size: configured.size, flipped: false) { r in
            configured.draw(in: r)
            NSColor.white.set()
            r.fill(using: .sourceAtop)
            return true
        }
        white.draw(in: box)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let variants: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (size, name) in variants {
    guard let data = render(size) else { continue }
    try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}
print("iconset written to \(outDir)")
