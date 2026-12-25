import AppKit
// Draws the app icon: swift scripts/icon.swift <output.iconset>
// Pulse bars rising out of the past, with now the brightest, as in the dropdown's graphs.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = size * scale, u = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 186 * u, yRadius: 186 * u)
    NSGradient(starting: color(0x0D1716), ending: color(0x23403C))!.draw(in: tile, angle: 90)
    // Few enough bars to stay separate at 16 pixels.
    let bars: [(height: CGFloat, alpha: CGFloat)] = px < 64 ? [(200, 0.6), (420, 0.8), (560, 1)] : [(150, 0.45), (300, 0.55), (210, 0.68), (430, 0.84), (560, 1)]
    let width: CGFloat = px < 64 ? 140 : 84, gap: CGFloat = px < 64 ? 64 : 40
    var x = 512 - (width * CGFloat(bars.count) + gap * CGFloat(bars.count - 1)) / 2
    for b in bars {
        color(0x5FE8D7, b.alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: x * u, y: 232 * u, width: width * u, height: b.height * u), xRadius: width / 2 * u, yRadius: width / 2 * u).fill()
        x += width + gap
    }
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
} }
