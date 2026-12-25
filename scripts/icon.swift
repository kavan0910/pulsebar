import AppKit
// Draws the app icon: swift scripts/icon.swift <output.iconset>
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = size * scale, u = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.07, green: 0.10, blue: 0.16, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 186 * u, yRadius: 186 * u).fill()
    let bars: [(CGFloat, NSColor)] = [(200, .systemTeal), (360, .systemTeal), (520, .systemGreen), (300, .systemTeal), (430, .systemTeal)]
    for (i, b) in bars.enumerated() {
        b.1.setFill()
        NSBezierPath(roundedRect: NSRect(x: (232 + CGFloat(i) * 118) * u, y: 252 * u, width: 88 * u, height: b.0 * u), xRadius: 30 * u, yRadius: 30 * u).fill()
    }
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
} }
