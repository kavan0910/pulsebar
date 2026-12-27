import AppKit
import PulsebarCore

/// Draws readouts as a template image, so macOS tints them to suit any menu bar.
enum MenuBarImage {
    private struct Segment { var label: String, value: String, widest: String, graph: [Double?]?; var stacked = false, alarmed = false }

    private static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    static let height: CGFloat = 20
    private static let graphWidth: CGFloat = 24, gap: CGFloat = 10
    /// Room for the pill behind a reading that needs attention; always reserved, so nothing moves when one appears.
    static let edge: CGFloat = 4

    private static func segment(_ m: Module, _ model: AppModel) -> Segment? {
        let s = model.snapshot
        func graph(_ metric: Metric) -> [Double?]? { model.settings.graphs ? Array(model.history.series(metric, .live).suffix(10)) : nil }
        switch m {
        case .cpu: return Segment(label: "CPU", value: s.cpu.map { Format.percent($0.total) } ?? "–", widest: "100%", graph: graph(.cpu))
        case .gpu: return s.gpu.map { Segment(label: "GPU", value: Format.percent($0.device), widest: "100%", graph: graph(.gpu)) }
        case .memory: return s.memory.map { Segment(label: "MEM", value: Format.percent($0.usedFraction), widest: "100%", graph: graph(.memory)) }
        case .disk: return s.disk.volumes.first.map { Segment(label: "SSD", value: Format.percent($0.usedFraction), widest: "100%", graph: nil) }
        case .network: return Segment(label: "↑ " + Format.shortRate(s.network.upRate), value: "↓ " + Format.shortRate(s.network.downRate), widest: "↓ 99.9M", graph: nil, stacked: true)
        case .sensors: return s.sensors.chipAverage.map { Segment(label: "TEMP", value: Format.temperature($0, fahrenheit: model.settings.fahrenheit), widest: "100°", graph: nil) }
        case .battery: return s.battery.map { Segment(label: $0.charging ? "CHG" : "BAT", value: "\($0.percent)%", widest: "100%", graph: nil) }
        case .clock: return Segment(label: Date().formatted(.dateTime.weekday(.abbreviated)).uppercased(), value: Date().formatted(date: .omitted, time: .shortened), widest: "00:00 AM", graph: nil)
        }
    }

    static func make(_ modules: [Module], _ model: AppModel) -> NSImage {
        let alarms = Set(model.findings.filter { $0.level > .busy }.map(\.kind.page))
        let segments = modules.compactMap { m in segment(m, model).map { var s = $0; s.alarmed = alarms.contains(.module(m)); return s } }
        func textWidth(_ s: Segment) -> CGFloat {
            let v = s.widest.size(withAttributes: [.font: s.stacked ? smallFont : valueFont]).width
            return ceil(max(v, s.label.size(withAttributes: [.font: s.stacked ? smallFont : labelFont]).width))
        }
        let widths = segments.map { textWidth($0) + ($0.graph == nil ? 0 : graphWidth + 4) }
        let total = 2 * edge + widths.reduce(0, +) + gap * CGFloat(max(0, segments.count - 1))
        let image = NSImage(size: NSSize(width: max(total, 16), height: height), flipped: false) { _ in
            var x = edge
            for (s, w) in zip(segments, widths) {
                var tx = x
                // A solid pill with the reading cut out of it: a warning that survives the menu bar's single colour.
                if s.alarmed {
                    NSColor.black.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x - edge, y: 0, width: w + 2 * edge, height: height), xRadius: 5, yRadius: 5).fill()
                }
                let ink = NSGraphicsContext.current?.cgContext
                ink?.saveGState()
                if s.alarmed { ink?.setBlendMode(.destinationOut) }
                if let g = s.graph { bars(g, in: NSRect(x: x, y: 2, width: graphWidth, height: height - 4)); tx += graphWidth + 4 }
                let top = s.stacked ? smallFont : labelFont, bottom = s.stacked ? smallFont : valueFont
                s.label.draw(at: NSPoint(x: tx, y: s.stacked ? 9 : 11), withAttributes: [.font: top, .foregroundColor: NSColor.black.withAlphaComponent(s.stacked || s.alarmed ? 1 : 0.75)])
                s.value.draw(at: NSPoint(x: tx, y: s.stacked ? -1 : -1.5), withAttributes: [.font: bottom, .foregroundColor: NSColor.black])
                ink?.restoreGState()
                x += w + gap
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The dropdown's rounded bars, small. A missing reading is a dot.
    private static func bars(_ values: [Double?], in r: NSRect) {
        let pitch = (r.width + 1) / CGFloat(values.count), w = pitch - 1
        NSColor.black.setFill()
        for (i, v) in values.enumerated() {
            let h: CGFloat = if let v { max(w, r.height * min(max(v, 0), 1)) } else { 1 }
            NSBezierPath(roundedRect: NSRect(x: r.minX + CGFloat(i) * pitch, y: r.minY, width: w, height: h), xRadius: min(w, h) / 2, yRadius: min(w, h) / 2).fill()
        }
    }

    /// Spoken by VoiceOver. Not a tooltip: one that changes while it is showing can be left stuck on screen.
    static func description(_ modules: [Module], _ model: AppModel) -> String {
        let s = model.snapshot
        let problems = model.findings.filter { $0.level > .busy }.map(\.title)
        return (problems + modules.compactMap { m in
            switch m {
            case .cpu: s.cpu.map { "CPU \(Format.percent($0.total))" }
            case .gpu: s.gpu.map { "GPU \(Format.percent($0.device))" }
            case .memory: s.memory.map { "Memory \(Format.percent($0.usedFraction))" }
            case .disk: s.disk.volumes.first.map { "Disk \(Format.percent($0.usedFraction)) full" }
            case .network: "Download \(Format.rate(s.network.downRate)), upload \(Format.rate(s.network.upRate))"
            case .sensors: s.sensors.chipAverage.map { "Chip \(Format.temperature($0, fahrenheit: model.settings.fahrenheit))" }
            case .battery: s.battery.map { "Battery \($0.percent)%" }
            case .clock: Date().formatted(date: .abbreviated, time: .shortened)
            }
        }).joined(separator: "\n")
    }
}
