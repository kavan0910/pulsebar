import PulsebarCore
import SwiftUI

/// A stretch of history on a time axis. Live grows from a short window to the full one, so it never starts mostly empty.
struct Timeline {
    let range: HistoryRange, slots: Int
    private let liveDates: [Date], now: Date

    init(_ history: History, _ range: HistoryRange, limit: Int = .max, now: Date = Date()) {
        self.range = range; self.now = now
        liveDates = range == .live ? history.liveDates : []
        slots = range == .live ? min(limit, [30, 60, 120].first { $0 >= history.liveDates.count } ?? 120) : range.shape.count
    }
    func values(_ m: Metric, _ history: History) -> [Double?] { Array(history.series(m, range, now: now).suffix(slots)) }

    func index(_ fraction: Double) -> Int { min(slots - 1, max(0, Int(fraction * Double(slots)))) }
    func fraction(_ i: Int) -> Double { (Double(i) + 0.5) / Double(slots) }

    /// nil where the live graph has no reading yet.
    private func date(_ i: Int) -> Date? {
        guard range == .live else { return History.bucketDate(i, range, now: now) }
        let j = liveDates.count - slots + i
        return liveDates.indices.contains(j) ? liveDates[j] : nil
    }
    func label(_ i: Int) -> String {
        guard let d = date(i) else { return "Not measured yet" }
        switch range {
        case .live: return i == slots - 1 ? "Now" : Format.ago((liveDates.last ?? d).timeIntervalSince(d))
        case .hour, .day: return d.formatted(date: .omitted, time: .shortened)
        case .week: return d.formatted(.dateTime.weekday(.abbreviated).hour())
        }
    }
    /// Tick labels at their place along the axis.
    var ticks: [(Double, String)] {
        switch range {
        case .live:
            guard let first = liveDates.first, let last = liveDates.last, liveDates.count > 1 else { return [(1, "Now")] }
            let step = last.timeIntervalSince(first) / Double(liveDates.count - 1)
            return [(0, Format.ago(step * Double(slots - 1))), (1, "Now")]
        case .hour: return [(0, "1 h ago"), (0.5, "30 min ago"), (1, "Now")]
        case .day, .week:
            let cal = Calendar.current
            let marks = (0..<slots).compactMap { i -> (Double, String)? in
                let d = History.bucketDate(i, range, now: now), before = History.bucketDate(i - 1, range, now: now)
                if range == .week { return cal.isDate(d, inSameDayAs: before) ? nil : (Double(i) / Double(slots), d.formatted(.dateTime.weekday(.abbreviated))) }
                let h = cal.component(.hour, from: d)
                return h % 6 == 0 && cal.component(.hour, from: before) != h ? (Double(i) / Double(slots), d.formatted(.dateTime.hour())) : nil
            }
            return marks.filter { $0.0 > 0.04 && $0.0 < 0.9 } + [(1, "Now")]
        }
    }
}

/// How a pair of readings is told apart: by side of the middle line and mark first, then by colour.
struct PairColors {
    var up = Theme.signal, down = Theme.counter, upMark = "", downMark = "", upName = "", downName = ""
    static let single = PairColors()
    /// Arrows and bars point the same way.
    static let network = PairColors(up: Theme.counter, down: Theme.signal, upMark: "↑", downMark: "↓", upName: "Upload", downName: "Download")
    static let disk = PairColors(upMark: "R", downMark: "W", upName: "Read", downName: "Write")
}

/// History as rounded bars. A missing reading is a dot on the baseline, so it can't be mistaken for zero.
struct PulseBars: View {
    let up: [Double?]
    /// Drawn below the middle line.
    var down: [Double?]?
    var colors = PairColors.single
    let ceiling: Double
    /// Bars at or past this take the warning colour.
    var limit: Double?

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Older readings fade, so the eye lands on now, but stay at 3:1 against the page.
        let oldest = Theme.increasesContrast ? 1.0 : scheme == .light ? 0.72 : 0.5
        Canvas { context, size in
            func aged(_ c: Color) -> GraphicsContext.Shading { .linearGradient(Gradient(colors: [c.opacity(oldest), c]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)) }
            let pitch = size.width / CGFloat(max(up.count, 1)), w = pitch > 3 ? min(pitch - 1.25, 7) : pitch * 0.68, gap = pitch - w
            let base = down == nil ? size.height : (size.height / 2).rounded()
            var normal = Path(), over = Path(), below = Path(), dots = Path()
            func bar(_ i: Int, _ v: Double, _ room: CGFloat) -> (x: CGFloat, h: CGFloat) {
                (CGFloat(i) * pitch + gap / 2, max(1.5, room * min(max(v / ceiling, 0), 1)))
            }
            let r = CGSize(width: w / 2, height: w / 2), room = down == nil ? base : base - 1
            for (i, v) in up.enumerated() {
                guard let v else {
                    let d = min(w, 2)
                    dots.addEllipse(in: CGRect(x: CGFloat(i) * pitch + (pitch - d) / 2, y: base - (down == nil ? d : d / 2), width: d, height: d))
                    continue
                }
                let b = bar(i, v, room), rect = CGRect(x: b.x, y: base - (down == nil ? 0 : 0.75) - b.h, width: w, height: b.h)
                if let limit, v >= limit { over.addRoundedRect(in: rect, cornerSize: r) } else { normal.addRoundedRect(in: rect, cornerSize: r) }
            }
            for (i, v) in (down ?? []).enumerated() {
                if let v { let b = bar(i, v, room); below.addRoundedRect(in: CGRect(x: b.x, y: base + 0.75, width: w, height: b.h), cornerSize: r) }
            }
            context.fill(dots, with: .color(Theme.gapDot))
            context.fill(normal, with: aged(colors.up))
            context.fill(over, with: aged(Theme.notice))
            context.fill(below, with: aged(colors.down))
        }
        .accessibilityHidden(true)
    }
}

/// Tick labels under a graph; while inspecting, the time under the cursor instead.
struct TimeAxis: View {
    let timeline: Timeline
    let pointer: Pointer
    var body: some View {
        GeometryReader { g in
            if let t = pointer.time {
                let i = timeline.index(t)
                label(timeline.label(i), timeline.fraction(i), g.size.width).foregroundStyle(Theme.ink).fontWeight(.medium)
            } else {
                ForEach(timeline.ticks, id: \.1) { label($0.1, $0.0, g.size.width) }.foregroundStyle(Theme.quiet)
            }
        }
        .font(.system(size: 10)).monospacedDigit().frame(height: 14).accessibilityHidden(true)
    }
    /// Centred on its place, but kept inside the axis.
    private func label(_ text: String, _ f: Double, _ width: CGFloat) -> some View {
        Text(text).fixedSize()
            .alignmentGuide(.leading) { d in -min(max(width * f - d.width / 2, 0), width - d.width) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The vertical line that follows the pointer.
struct Cursor: View {
    let timeline: Timeline
    let pointer: Pointer
    var body: some View {
        GeometryReader { g in
            if let t = pointer.time {
                Theme.ink.opacity(0.55).frame(width: 1).offset(x: (g.size.width * timeline.fraction(timeline.index(t))).rounded() - 0.5)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension View {
    /// Moves the shared cursor with the mouse.
    func inspectsTime(_ pointer: Pointer) -> some View {
        overlay {
            GeometryReader { g in
                Color.clear.contentShape(.rect).onContinuousHover { phase in
                    if case .active(let p) = phase { pointer.time = min(max(p.x / g.size.width, 0), 1) } else { pointer.time = nil }
                }
            }
        }
    }
}

/// The large graph on a detail page, with its range buttons, scale, cursor and readout.
struct DetailGraph: View {
    @Bindable var model: AppModel
    let name: String
    let up: Metric
    var down: Metric?
    var colors = PairColors.single
    /// Fixed top of the scale; nil picks a round number above the data, no lower than `floor`.
    var ceiling: Double?
    var floor = 1.0
    var limit: Double?
    var height: CGFloat = 116
    var showsRanges = true
    let format: (Double) -> String

    var body: some View {
        let line = Timeline(model.history, model.range)
        let a = line.values(up, model.history), b = down.map { line.values($0, model.history) }
        let peakUp = a.compactMap(\.self).max(), peakDown = b?.compactMap(\.self).max()
        let top = ceiling ?? Format.niceCeiling(max(peakUp ?? 0, peakDown ?? 0), atLeast: floor)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                if showsRanges { ranges } else { Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink) }
                Spacer(minLength: 4)
                Readout(timeline: line, pointer: model.pointer, up: a, down: b, colors: colors, peakUp: peakUp, peakDown: peakDown, format: format)
            }
            .frame(height: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(format(top).replacingOccurrences(of: ".0 ", with: " "))
                    Spacer()
                    if let limit {
                        Path { $0.move(to: CGPoint(x: 0, y: 0.5)); $0.addLine(to: CGPoint(x: 14, y: 0.5)) }.stroke(Theme.notice, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(width: 14, height: 1)
                        Text("Your \(format(limit)) limit")
                    }
                }
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.quiet).accessibilityHidden(true)
                PulseBars(up: a, down: b, colors: colors, ceiling: top, limit: limit)
                    .frame(height: height)
                    .background(alignment: .top) { Theme.track.frame(height: 1) }
                    .background { Theme.track.frame(height: 1).frame(maxHeight: .infinity, alignment: down == nil ? .bottom : .center) }
                    .overlay(alignment: .topLeading) { if let limit, limit < top { limitLine(limit, top) } }
                    .overlay { Cursor(timeline: line, pointer: model.pointer) }
                    .overlay { if peakUp == nil { Text("Nothing recorded in this period").font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(6).background(Theme.page, in: .rect(cornerRadius: 6)) } }
                    .inspectsTime(model.pointer)
                TimeAxis(timeline: line, pointer: model.pointer).padding(.top, 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name) history")
        .accessibilityChartDescriptor(ChartDescription(name: name, series: b.map { [(colors.upName, a), (colors.downName, $0)] } ?? [(name, a)], timeline: line, top: top, format: format))
    }

    private var ranges: some View {
        HStack(spacing: 2) {
            ForEach(HistoryRange.allCases, id: \.self) { r in
                PillButton(id: "range-\(r.rawValue)", pointer: model.pointer, selected: model.range == r) { model.range = r } label: {
                    Text(r.rawValue).font(.system(size: 11, weight: model.range == r ? .semibold : .regular))
                        .foregroundStyle(model.range == r ? Theme.ink : Theme.quiet).padding(.horizontal, 7).frame(height: 22)
                }
                .accessibilityLabel(r.spoken)
            }
        }
        .padding(.leading, -2)
    }

    private func limitLine(_ limit: Double, _ top: Double) -> some View {
        Path { p in let y = height * (1 - limit / top); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: 2000, y: y)) }
            .stroke(Theme.notice.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).clipped()
    }
}

/// The peak, or the reading under the cursor.
private struct Readout: View {
    let timeline: Timeline, pointer: Pointer
    let up: [Double?], down: [Double?]?, colors: PairColors
    let peakUp: Double?, peakDown: Double?
    let format: (Double) -> String
    var body: some View {
        let i = pointer.time.map(timeline.index)
        let a = i.map { up[$0] } ?? peakUp, b = i.map { n in down.flatMap { $0[n] } } ?? peakDown
        HStack(spacing: 4) {
            if i == nil, a != nil { Text("Peak").foregroundStyle(Theme.quiet) }
            if i != nil, a == nil { Text("No reading").foregroundStyle(Theme.quiet) }
            if let a { if down != nil { Text(colors.upMark).foregroundStyle(colors.up) }; Text(format(a)) }
            if down != nil, let b { Text(colors.downMark).foregroundStyle(colors.down); Text(format(b)) }
        }
        .font(Theme.figure(12)).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
    }
}

/// Lets VoiceOver explore the graph and play it as sound.
private struct ChartDescription: AXChartDescriptorRepresentable {
    let name: String, series: [(String, [Double?])], timeline: Timeline, top: Double, format: (Double) -> String
    func makeChartDescriptor() -> AXChartDescriptor {
        let labels = (0..<timeline.slots).map { timeline.label($0) }, format = format
        let x = AXNumericDataAxisDescriptor(title: "Time", range: 0...Double(max(timeline.slots - 1, 1)), gridlinePositions: []) { v in
            let i = Int(v); return labels.indices.contains(i) ? labels[i] : ""
        }
        let y = AXNumericDataAxisDescriptor(title: name, range: 0...top, gridlinePositions: []) { format($0) }
        let lines = series.map { name, values in
            AXDataSeriesDescriptor(name: name, isContinuous: false, dataPoints: values.enumerated().compactMap { i, v in v.map { AXDataPoint(x: Double(i), y: $0) } })
        }
        return AXChartDescriptor(title: name, summary: nil, xAxis: x, yAxis: y, series: lines)
    }
}

private extension HistoryRange {
    var spoken: String { switch self { case .live: "Live"; case .hour: "Last hour"; case .day: "Last 24 hours"; case .week: "Last 7 days" } }
}
