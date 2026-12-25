import PulsebarCore
import SwiftUI

/// The whole Mac at a glance: a verdict, then every reading on one shared time axis.
struct Overview: View {
    let model: AppModel
    private static let nameWidth: CGFloat = 100, graphWidth: CGFloat = 156, laneHeight: CGFloat = 63

    private struct Lane {
        var module: Module, title: String, note: String, up: Metric, down: Metric?, colors: PairColors, ceiling: Double, limit: Double?, finding: Finding?, format: (Double) -> String
        init(_ module: Module, _ title: String, _ note: String, _ up: Metric, down: Metric? = nil, colors: PairColors = .single, ceiling: Double = 1, limit: Double? = nil, finding: Finding? = nil, format: @escaping (Double) -> String) {
            self.module = module; self.title = title; self.note = note; self.up = up; self.down = down; self.colors = colors
            self.ceiling = ceiling; self.limit = limit; self.finding = finding; self.format = format
        }
    }

    var body: some View {
        let line = Timeline(model.history, .live, limit: 60), findings = model.findings, lanes = lanes(line)
        VStack(alignment: .leading, spacing: 0) {
            verdict(findings)
            VStack(spacing: 0) {
                ForEach(lanes, id: \.title) { lane in
                    if lane.title != lanes.first?.title { Theme.track.frame(height: 1) }
                    row(lane, line)
                }
            }
            .overlay(alignment: .leading) {
                Cursor(timeline: line, pointer: model.pointer).frame(width: Self.graphWidth).padding(.leading, Self.nameWidth)
            }
            .padding(.top, 14)
            TimeAxis(timeline: line, pointer: model.pointer).frame(width: Self.graphWidth).padding(.leading, Self.nameWidth).padding(.top, 2)
            Spacer(minLength: 12)
            tiles
        }
        .frame(height: 556, alignment: .top)
    }

    // MARK: Verdict

    private func verdict(_ findings: [Finding]) -> some View {
        let worst = findings.first
        return VStack(alignment: .leading, spacing: 4) {
            StateTitle(title: worst?.title ?? (model.snapshot.cpu == nil ? "Taking a first reading" : "Running smoothly"), level: worst?.level, size: 22)
            Text(explanation(findings)).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private func explanation(_ findings: [Finding]) -> String {
        if model.snapshot.cpu == nil { return "The first figures take a couple of seconds." }
        guard let worst = findings.first else {
            guard let p = model.topCPU.first, p.cpu >= 10 else { return "Nothing needs your attention." }
            return "Nothing needs your attention. \(brief(p.name)) is the busiest process."
        }
        let s = model.snapshot
        let cause: String? = switch worst.kind {
        case .memory: model.topMemory.first.map { "\(brief($0.name)) is using the most, \(Format.memory($0.memory))." }
        case .temperature, .cpu: model.topCPU.first.map { "\(brief($0.name)) is using the most CPU." }
        case .disk: s.disk.volumes.first { $0.path == "/" }.map { "\(Format.storage(Double($0.available))) free on \(brief($0.name))." }
        case .battery: s.battery.map { b in b.minutesLeft.map { "\(b.percent)% left, about \(Format.duration(minutes: $0))." } ?? "\(b.percent)% left." }
        }
        let others = findings.dropFirst().filter { $0.level > .busy }.map(\.kind.page.title)
        return [cause, others.isEmpty ? nil : "Check \(others.formatted(.list(type: .and))) too."].compactMap(\.self).joined(separator: " ")
    }

    /// Keeps a long name from pushing the rest of the sentence out of view.
    private func brief(_ name: String) -> String {
        let short = name.components(separatedBy: " (")[0]
        return short.count > 28 ? short.prefix(27).trimmingCharacters(in: .whitespaces) + "…" : short
    }

    // MARK: Lanes

    private func lanes(_ line: Timeline) -> [Lane] {
        let s = model.snapshot, h = model.history
        func top(_ a: Metric, _ b: Metric, _ floor: Double) -> Double {
            Format.niceCeiling((line.values(a, h) + line.values(b, h)).compactMap(\.self).max() ?? 0, atLeast: floor)
        }
        var out = [Lane(.cpu, "CPU", s.cpu == nil ? "Measuring…" : model.topCPU.first?.name ?? "\(s.cpu!.cores.count) cores", .cpu, finding: model.finding(.cpu), format: Format.percent)]
        if let g = s.gpu { out.append(Lane(.gpu, "GPU", g.watts.map(PageView.watts) ?? g.name, .gpu, format: Format.percent)) }
        if let m = s.memory { out.append(Lane(.memory, "Memory", "\(Format.memory(m.used)) used", .memory, finding: model.finding(.memory), format: Format.percent)) }
        if s.sensors.chipAverage != nil {
            out.append(Lane(.sensors, "Chip", s.sensors.chipHottest.map { "Hottest \(PageView.temperature($0, model))" } ?? "Average", .temperature, ceiling: 110,
                            limit: model.settings.alerts.temperatureCelsius, finding: model.finding(.temperature)) { PageView.temperature($0, model) })
        }
        out.append(Lane(.network, "Network", s.network.interface == nil ? "Not connected" : s.network.wifiSignal != nil ? "Wi-Fi" : "Connected", .netUp, down: .netDown, colors: .network, ceiling: top(.netDown, .netUp, 1e5), format: Format.rate))
        out.append(Lane(.disk, "Disk", s.disk.volumes.first { $0.path == "/" }.map { "\(Format.storage(Double($0.available))) free" } ?? "", .diskRead, down: .diskWrite, colors: .disk, ceiling: top(.diskRead, .diskWrite, 1e6), finding: model.finding(.disk), format: Format.rate))
        return out
    }

    private func row(_ lane: Lane, _ line: Timeline) -> some View {
        let id = "lane-\(lane.title)", a = line.values(lane.up, model.history), b = lane.down.map { line.values($0, model.history) }
        return Button { model.page = .module(lane.module) } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lane.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 3) {
                        if let s = lane.finding?.level.symbol { Image(systemName: s).font(.system(size: 9)) }
                        Text(lane.finding.map { $0.level == .busy ? lane.note : $0.short } ?? lane.note)
                    }
                    .font(.system(size: 11)).foregroundStyle(lane.finding.map { $0.level > .busy } == true ? Theme.color(lane.finding?.level) : Theme.quiet)
                }
                .lineLimit(1).padding(.trailing, 10).frame(width: Self.nameWidth, alignment: .leading)
                PulseBars(up: a, down: b, colors: lane.colors, ceiling: lane.ceiling, limit: lane.limit).frame(width: Self.graphWidth, height: 42)
                    .inspectsTime(model.pointer)
                LaneValue(timeline: line, pointer: model.pointer, up: a, down: b, colors: lane.colors, isDisk: lane.module == .disk, format: lane.format, level: lane.finding?.level)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: Self.laneHeight)
            .background { LaneHighlight(id: id, pointer: model.pointer) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle()).onHover { model.pointer.over = $0 ? id : model.pointer.over == id ? nil : model.pointer.over }
        .accessibilityHint("Opens \(lane.module.title)")
    }

    // MARK: Readings that don't need a graph

    private var tiles: some View {
        let s = model.snapshot
        return HStack(spacing: 0) {
            if let b = s.battery {
                tile(.battery, "Battery", "\(b.percent)%", model.finding(.battery)?.short ?? PageView.batteryState(b), model.finding(.battery)?.level)
                divider
            }
            if let w = s.systemWatts { tile(.sensors, "Power", PageView.watts(w), "Whole Mac", nil); divider }
            TimelineView(.everyMinute) { t in
                tile(.clock, "Time", t.date.formatted(date: .omitted, time: .shortened), t.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), nil)
            }
        }
        .frame(height: 62)
    }
    private var divider: some View { Theme.track.frame(width: 1).padding(.vertical, 6).padding(.trailing, 12) }

    private func tile(_ m: Module, _ title: String, _ value: String, _ note: String, _ level: Finding.Level?) -> some View {
        let id = "tile-\(title)"
        return Button { model.page = .module(m) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                Text(value).font(Theme.figure(17)).foregroundStyle(Theme.color(level))
                HStack(spacing: 3) {
                    if let s = level?.symbol { Image(systemName: s).font(.system(size: 9)) }
                    Text(note)
                }
                .font(.system(size: 11)).foregroundStyle(level == nil ? Theme.quiet : Theme.color(level))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 62)
            .background { LaneHighlight(id: id, pointer: model.pointer) }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle()).onHover { model.pointer.over = $0 ? id : model.pointer.over == id ? nil : model.pointer.over }
        .accessibilityElement(children: .combine).accessibilityHint("Opens \(m.title)")
    }
}

private struct LaneHighlight: View {
    let id: String, pointer: Pointer
    var body: some View { if pointer.over == id { RoundedRectangle(cornerRadius: 8).fill(Theme.hover).padding(.horizontal, -8).padding(.vertical, 2) } }
}

/// The latest reading, or the one under the cursor.
private struct LaneValue: View {
    let timeline: Timeline, pointer: Pointer
    let up: [Double?], down: [Double?]?
    let colors: PairColors, isDisk: Bool
    let format: (Double) -> String
    let level: Finding.Level?
    var body: some View {
        let i = pointer.time.map(timeline.index) ?? timeline.slots - 1
        if let down {
            VStack(alignment: .trailing, spacing: 1) {
                pair(isDisk ? "Read" : "Upload", colors.upMark, colors.up, up[i])
                pair(isDisk ? "Write" : "Download", colors.downMark, colors.down, down[i])
            }
        } else {
            Text(up[i].map(format) ?? "–").font(Theme.figure(20)).foregroundStyle(Theme.color(level))
        }
    }
    private func pair(_ name: String, _ mark: String, _ color: Color, _ v: Double?) -> some View {
        HStack(spacing: 4) {
            Text(mark).font(Theme.figure(11, .semibold)).foregroundStyle(color).accessibilityLabel(name)
            Text(v.map(format) ?? "–").font(Theme.figure(12)).foregroundStyle(Theme.ink)
        }
        .lineLimit(1)
    }
}
