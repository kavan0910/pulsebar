import Foundation

public enum Format {
    private static func scaled(_ value: Double, base: Double, units: [String]) -> (String, String) {
        var v = max(0, value), i = 0
        while i < units.count - 1, v.rounded() >= base { v /= base; i += 1 }
        let text = i == 0 || v >= 99.95 ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return (text, units[i])
    }
    /// 1024-based, like Activity Monitor's memory tab.
    public static func memory(_ bytes: UInt64) -> String {
        let (v, u) = scaled(Double(bytes), base: 1024, units: ["B", "KB", "MB", "GB", "TB"]); return "\(v) \(u)"
    }
    /// 1000-based, like Finder.
    public static func storage(_ bytes: Double) -> String {
        let (v, u) = scaled(bytes, base: 1000, units: ["B", "KB", "MB", "GB", "TB"]); return "\(v) \(u)"
    }
    public static func rate(_ bytesPerSecond: Double) -> String { storage(bytesPerSecond) + "/s" }
    /// At most five characters, for the menu bar.
    public static func shortRate(_ bytesPerSecond: Double) -> String {
        let (v, u) = scaled(bytesPerSecond / 1000, base: 1000, units: ["K", "M", "G"]); return v + u
    }
    public static func percent(_ fraction: Double) -> String { "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%" }
    public static func temperature(_ celsius: Double, fahrenheit: Bool) -> String {
        "\(Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()))°"
    }
    public static func duration(minutes: Int) -> String {
        let d = minutes / 1440, h = minutes % 1440 / 60, m = minutes % 60
        return d > 0 ? "\(d)d \(h)h" : h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
    /// "40 s ago", "4 min ago", "3 h ago".
    public static func ago(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        return s < 1 ? "Now" : s < 59.5 ? "\(Int(s.rounded())) s ago" : s < 3570 ? "\(Int((s / 60).rounded())) min ago" : "\(Int((s / 3600).rounded())) h ago"
    }
    /// The next 1, 2 or 5 above a value, so a graph's scale is a round number and rarely moves.
    public static func niceCeiling(_ value: Double, atLeast floor: Double) -> Double {
        let v = max(value, floor), magnitude = pow(10, Foundation.floor(log10(v)))
        return [1, 2, 5, 10].map { $0 * magnitude }.first { $0 >= v * 0.999_999 } ?? v
    }
}
