import AppKit
import PulsebarCore
import SwiftUI

/// Colour says what state something is in, never which page you're on.
enum Theme {
    /// Increase Contrast, in System Settings. Read when a window opens, because colours may be resolved on any thread.
    /// Pictures set it themselves, because macOS won't lend out that appearance.
    nonisolated(unsafe) static var increasesContrast = false
    static func readContrast() { increasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    /// Measured data, and the current selection.
    static let signal = dynamic(light: 0x0A756E, dark: 0x4FD8C8, lightContrast: 0x005A55, darkContrast: 0x7DF2E4)
    /// The opposite direction: uploads and writes.
    static let counter = dynamic(light: 0x4A5FC4, dark: 0x9AAEFF, lightContrast: 0x2C3E9B, darkContrast: 0xC0CCFF)
    static let notice = dynamic(light: 0x9A5200, dark: 0xFFB84D, lightContrast: 0x733C00, darkContrast: 0xFFD08A)
    static let urgent = dynamic(light: 0xC4281C, dark: 0xFF8276, lightContrast: 0x941208, darkContrast: 0xFFABA3)

    static let ink = dynamic(light: 0x12201F, dark: 0xF0F5F4, lightContrast: 0x000000, darkContrast: 0xFFFFFF)
    static let quiet = dynamic(light: 0x566362, dark: 0xA3B0AE, lightContrast: 0x2F3A39, darkContrast: 0xD5DEDC)
    static let page = dynamic(light: 0xF8FBFA, dark: 0x111919, lightContrast: 0xFFFFFF, darkContrast: 0x000000)
    /// The page is lit slightly from above.
    static let pageTop = dynamic(light: 0xFFFFFF, dark: 0x182423, lightContrast: 0xFFFFFF, darkContrast: 0x000000)
    /// Empty track, dots for missing readings, hairlines.
    static let track = dynamic(light: 0xE3EBE9, dark: 0x263230, lightContrast: 0xC4CFCD, darkContrast: 0x465553)
    static let gapDot = dynamic(light: 0x82908E, dark: 0x6B7B79, lightContrast: 0x6A7775, darkContrast: 0x9AA8A6)
    static let hover = dynamic(light: 0xF0F6F4, dark: 0x1A2524, lightContrast: 0xE2ECEA, darkContrast: 0x1F2C2A)

    static func color(_ level: Finding.Level?) -> Color {
        switch level { case .urgent: urgent; case .notice: notice; case .busy, nil: ink }
    }

    /// Figures are rounded like the bars; words are the plain system face.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .rounded).monospacedDigit() }

    private static func dynamic(light: Int, dark: Int, lightContrast: Int, darkContrast: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let isDark = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let more = increasesContrast
            return rgb(isDark ? (more ? darkContrast : dark) : (more ? lightContrast : light))
        })
    }
    private nonisolated static func rgb(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

extension Finding.Level {
    /// Paired with every state colour, so colour never carries the meaning alone.
    var symbol: String? {
        switch self { case .urgent: "exclamationmark.octagon.fill"; case .notice: "exclamationmark.triangle.fill"; case .busy: nil }
    }
}
