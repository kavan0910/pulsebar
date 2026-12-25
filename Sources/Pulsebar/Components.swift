import PulsebarCore
import SwiftUI

extension Module {
    var tint: Color {
        switch self {
        case .cpu: .blue; case .gpu: .purple; case .memory: .teal; case .disk: .orange
        case .network: .green; case .sensors: .red; case .battery: .mint; case .clock: .indigo
        }
    }
}

struct Row: View {
    let label: String, value: String
    var dot: Color?
    init(_ label: String, _ value: String, dot: Color? = nil) { self.label = label; self.value = value; self.dot = dot }
    var body: some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        .font(.system(size: 12)).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A level bar made of coloured parts.
struct Meter: View {
    let parts: [(Double, Color)]
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                ForEach(parts.indices, id: \.self) { i in parts[i].1.frame(width: max(0, g.size.width * min(parts[i].0, 1))) }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 8).background(.quaternary).clipShape(.capsule).accessibilityHidden(true)
    }
}

struct HistoryGraph: View {
    struct Line { var values: [Double?]; var color: Color; var name: String }
    let lines: [Line]
    /// Fixed top of the scale; nil scales to the data.
    var ceiling: Double?
    var format: (Double) -> String
    private var top: Double { ceiling ?? max(lines.flatMap(\.values).compactMap(\.self).max() ?? 0, .leastNonzeroMagnitude) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                for f in [0.0, 0.5, 1.0] {
                    let y = 0.5 + (size.height - 1) * f
                    context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(.secondary.opacity(0.2)), lineWidth: 1)
                }
                for line in lines { draw(line, context, size) }
            }
            .frame(height: 76)
            .overlay { if !lines.contains(where: { $0.values.contains { $0 != nil } }) { Text("Collecting data…").font(.system(size: 11)).foregroundStyle(.secondary) } }
            HStack(spacing: 10) {
                if lines.count > 1 {
                    ForEach(lines.indices, id: \.self) { i in
                        HStack(spacing: 4) { Circle().fill(lines[i].color).frame(width: 6, height: 6); Text(lines[i].name) }
                    }
                }
                Spacer()
                let peak = lines.flatMap(\.values).compactMap(\.self).max()
                if let peak { Text("Peak \(format(peak))").monospacedDigit() }
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func draw(_ line: Line, _ context: GraphicsContext, _ size: CGSize) {
        let step = size.width / CGFloat(max(line.values.count - 1, 1))
        // Missing readings split the line, so a gap never looks like a measurement.
        var run: [CGPoint] = []
        func flush() {
            defer { run = [] }
            guard let first = run.first, let last = run.last else { return }
            if run.count == 1 { context.fill(Path(ellipseIn: CGRect(x: first.x - 1, y: first.y - 1, width: 2, height: 2)), with: .color(line.color)); return }
            var path = Path(); path.addLines(run)
            var area = path
            area.addLine(to: CGPoint(x: last.x, y: size.height)); area.addLine(to: CGPoint(x: first.x, y: size.height)); area.closeSubpath()
            context.fill(area, with: .color(line.color.opacity(0.16)))
            context.stroke(path, with: .color(line.color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        for (i, v) in line.values.enumerated() {
            if let v { run.append(CGPoint(x: CGFloat(i) * step, y: 1 + (size.height - 2) * (1 - min(max(v / top, 0), 1)))) } else { flush() }
        }
        flush()
    }
}

struct ProcessList: View {
    let title: String, items: [ProcessUsage], empty: String
    let value: (ProcessUsage) -> String
    var body: some View {
        Section(title) {
            if items.isEmpty { Text(empty).font(.system(size: 12)).foregroundStyle(.tertiary) }
            ForEach(items) { p in
                HStack(spacing: 6) {
                    Image(nsImage: NSRunningApplication(processIdentifier: p.id)?.icon ?? NSWorkspace.shared.icon(for: .unixExecutable))
                        .resizable().frame(width: 15, height: 15).accessibilityHidden(true)
                    Text(p.name).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(value(p)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.system(size: 12)).lineLimit(1)
            }
        }
        // Reserve the full list's height so the dropdown doesn't jump as processes come and go.
        .frame(minHeight: 146, alignment: .top)
    }
}
