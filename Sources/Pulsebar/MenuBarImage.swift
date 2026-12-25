import AppKit
import PulsebarCore

/// Draws readouts as a template image, so macOS tints them to suit any menu bar.
enum MenuBarImage {
    private struct Segment { var label: String, value: String, widest: String, graph: [Double?]?; var stacked = false }

    private static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    private static let height: CGFloat = 20, graphWidth: CGFloat = 24, gap: CGFloat = 9

    private static func segment(_ m: Module, _ model: AppModel) -> Segment? {
        let s = model.snapshot
        func graph(_ metric: Metric) -> [Double?]? { model.settings.graphs ? Array(model.history.series(metric, .live).suffix(12)) : nil }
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
        let segments = modules.compactMap { segment($0, model) }
        func textWidth(_ s: Segment) -> CGFloat {
            let v = s.widest.size(withAttributes: [.font: s.stacked ? smallFont : valueFont]).width
            return ceil(max(v, s.label.size(withAttributes: [.font: s.stacked ? smallFont : labelFont]).width))
        }
        let widths = segments.map { textWidth($0) + ($0.graph == nil ? 0 : graphWidth + 4) }
        let total = widths.reduce(0, +) + gap * CGFloat(max(0, segments.count - 1))
        let image = NSImage(size: NSSize(width: max(total, 16), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (s, w) in zip(segments, widths) {
                var tx = x
                if let g = s.graph { bars(g, in: NSRect(x: x, y: 2, width: graphWidth, height: height - 4)); tx += graphWidth + 4 }
                let top = s.stacked ? smallFont : labelFont, bottom = s.stacked ? smallFont : valueFont
                s.label.draw(at: NSPoint(x: tx, y: s.stacked ? 9 : 11), withAttributes: [.font: top, .foregroundColor: NSColor.black.withAlphaComponent(s.stacked ? 1 : 0.7)])
                s.value.draw(at: NSPoint(x: tx, y: s.stacked ? -1 : -1.5), withAttributes: [.font: bottom, .foregroundColor: NSColor.black])
                x += w + gap
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func bars(_ values: [Double?], in r: NSRect) {
        let step = r.width / CGFloat(values.count)
        NSColor.black.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5).fill()
        NSColor.black.setFill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5).addClip()
        for (i, v) in values.enumerated() {
            guard let v else { continue }
            NSRect(x: r.minX + CGFloat(i) * step, y: r.minY, width: step - 0.5, height: max(1, r.height * min(max(v, 0), 1))).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Spoken by VoiceOver and shown as the tooltip.
    static func description(_ modules: [Module], _ model: AppModel) -> String {
        let s = model.snapshot
        return modules.compactMap { m in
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
        }.joined(separator: "\n")
    }
}
