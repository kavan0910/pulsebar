import PulsebarCore
import SwiftUI

struct Dropdown: View {
    @Bindable var model: AppModel
    var openSettings: () -> Void = {}

    private var modules: [Module] { Module.allCases.filter { $0 != .battery || model.snapshot.battery != nil } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(modules) { m in
                    Button { model.selected = m } label: {
                        Image(systemName: m.symbol).font(.system(size: 14))
                            .foregroundStyle(model.selected == m ? m.tint : .secondary)
                            .frame(maxWidth: .infinity).frame(height: 30)
                            .background(model.selected == m ? m.tint.opacity(0.15) : .clear, in: .rect(cornerRadius: 7))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain).help(m.title).accessibilityLabel(m.title)
                    .accessibilityAddTraits(model.selected == m ? .isSelected : [])
                }
            }
            .padding(8)
            Divider()
            VStack(alignment: .leading, spacing: 14) { page }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                Button("Activity Monitor") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }
                Spacer()
                Button("Settings…", action: openSettings)
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .frame(width: 330)
    }

    @ViewBuilder private var page: some View {
        switch model.selected {
        case .cpu: cpu
        case .gpu: gpu
        case .memory: memory
        case .disk: disk
        case .network: network
        case .sensors: sensors
        case .battery: battery
        case .clock: ClockPage(cities: model.settings.cities)
        }
    }

    private func header(_ value: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(model.selected.title).font(.system(size: 15, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit()
        }
    }
    private func line(_ m: Metric, _ color: Color, _ name: String = "") -> HistoryGraph.Line {
        .init(values: model.history.series(m, model.range), color: color, name: name)
    }
    private func graph(_ lines: [HistoryGraph.Line], ceiling: Double? = nil, _ format: @escaping (Double) -> String) -> some View {
        VStack(spacing: 8) {
            Picker("Time range", selection: $model.range) { ForEach(HistoryRange.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            HistoryGraph(lines: lines, ceiling: ceiling, format: format)
        }
    }
    private func temperature(_ c: Double) -> String { Format.temperature(c, fahrenheit: model.settings.fahrenheit) + (model.settings.fahrenheit ? "F" : "C") }
    private func watts(_ w: Double) -> String { String(format: "%.1f W", w) }
    private func unavailable(_ text: String) -> some View { Text(text).font(.system(size: 12)).foregroundStyle(.secondary) }

    @ViewBuilder private var cpu: some View {
        if let c = model.snapshot.cpu {
            header(Format.percent(c.total), "\(c.cores.count) cores")
            graph([line(.cpu, .blue)], ceiling: 1, Format.percent)
            let clusters = Dictionary(grouping: c.cores, by: \.cluster).sorted { $0.key > $1.key }
            HStack(alignment: .top, spacing: 16) {
                ForEach(clusters, id: \.key) { name, cores in
                    Section("\(name) cores") {
                        HStack(spacing: 4) {
                            ForEach(cores, id: \.id) { core in
                                GeometryReader { g in
                                    VStack(spacing: 0) { Spacer(minLength: 0); Color.blue.frame(height: g.size.height * core.load) }
                                }
                                .background(.quaternary).clipShape(.rect(cornerRadius: 3))
                                .accessibilityElement().accessibilityLabel("Core \(core.id + 1)").accessibilityValue(Format.percent(core.load))
                            }
                        }
                        .frame(height: 36)
                    }
                }
            }
            VStack(spacing: 5) {
                Row("User", Format.percent(c.user))
                Row("System", Format.percent(c.system))
                Row("Load average", c.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  "))
                Row("Uptime", Format.duration(minutes: Int(c.uptime / 60)))
            }
            ProcessList(title: "Busiest processes", items: model.topCPU, empty: "Measuring…") { String(format: "%.1f%%", $0.cpu) }
        } else { header("–", ""); unavailable("Measuring…") }
    }

    @ViewBuilder private var gpu: some View {
        if let g = model.snapshot.gpu {
            header(Format.percent(g.device), [g.name, g.coreCount.map { "\($0) cores" }].compactMap(\.self).joined(separator: ", "))
            graph([line(.gpu, .purple)], ceiling: 1, Format.percent)
            VStack(spacing: 5) {
                if let r = g.renderer { Row("Renderer", Format.percent(r)) }
                if let t = g.tiler { Row("Tiler", Format.percent(t)) }
                if let m = g.memoryBytes { Row("Memory in use", Format.memory(m)) }
                if let w = g.watts { Row("Power", watts(w)) }
            }
        } else { header("–", ""); unavailable("This Mac doesn't report GPU load.") }
    }

    @ViewBuilder private var memory: some View {
        if let m = model.snapshot.memory {
            let total = Double(m.total)
            header(Format.percent(m.usedFraction), "\(Format.memory(m.used)) of \(Format.memory(m.total))")
            graph([line(.memory, .teal)], ceiling: 1, Format.percent)
            Meter(parts: [(Double(m.app) / total, .teal), (Double(m.wired) / total, .orange), (Double(m.compressed) / total, .pink)])
            VStack(spacing: 5) {
                Row("App", Format.memory(m.app), dot: .teal)
                Row("Wired", Format.memory(m.wired), dot: .orange)
                Row("Compressed", Format.memory(m.compressed), dot: .pink)
                Row("Cached files", Format.memory(m.cached))
                Row("Swap", "\(Format.memory(m.swapUsed)) of \(Format.memory(m.swapTotal))")
                Row("Pressure", m.pressure == .normal ? "Normal" : m.pressure == .warning ? "High" : "Critical")
            }
            ProcessList(title: "Using the most memory", items: model.topMemory, empty: "Measuring…") { Format.memory($0.memory) }
        } else { header("–", "") }
    }

    @ViewBuilder private var disk: some View {
        let d = model.snapshot.disk
        header(d.volumes.first.map { Format.percent($0.usedFraction) } ?? "–", d.volumes.first.map { "\(Format.storage(Double($0.available))) free" } ?? "")
        graph([line(.diskRead, .orange, "Read"), line(.diskWrite, .pink, "Write")], Format.rate)
        VStack(spacing: 5) { Row("Read", Format.rate(d.readRate), dot: .orange); Row("Write", Format.rate(d.writeRate), dot: .pink) }
        ForEach(d.volumes, id: \.path) { v in
            VStack(spacing: 5) {
                Row(v.name, "\(Format.storage(Double(v.available))) free of \(Format.storage(Double(v.total)))")
                Meter(parts: [(v.usedFraction, .orange)])
            }
        }
        ProcessList(title: "Your busiest processes", items: model.topDisk, empty: "No disk activity right now") { "R \(Format.rate($0.inRate))  W \(Format.rate($0.outRate))" }
    }

    @ViewBuilder private var network: some View {
        let n = model.snapshot.network
        header("↓ " + Format.rate(n.downRate), n.interface == nil ? "Not connected" : n.wifiSignal != nil ? "Wi-Fi" : "Connected")
        graph([line(.netDown, .green, "Download"), line(.netUp, .blue, "Upload")], Format.rate)
        VStack(spacing: 5) {
            Row("Download", Format.rate(n.downRate), dot: .green)
            Row("Upload", Format.rate(n.upRate), dot: .blue)
            Row("Since Pulsebar opened", "↓ \(Format.storage(Double(n.sessionDown)))  ↑ \(Format.storage(Double(n.sessionUp)))")
            if let a = n.address { Row("Local address", a) }
            if let s = n.wifiSignal { Row("Wi-Fi signal", "\(s) dBm" + (n.wifiLinkRate.map { ", \(Int($0)) Mbps link" } ?? "")) }
            if n.vpnActive { Row("VPN", "Active") }
        }
        ProcessList(title: "Busiest processes", items: model.topNetwork, empty: "No traffic right now") { "↓ \(Format.rate($0.inRate))  ↑ \(Format.rate($0.outRate))" }
    }

    @ViewBuilder private var sensors: some View {
        let s = model.snapshot.sensors
        header(s.chipAverage.map(temperature) ?? "–", "Chip average")
        graph([line(.temperature, .red)], ceiling: 110, temperature)
        VStack(spacing: 5) {
            if let t = s.chipHottest { Row("Chip, hottest point", temperature(t)) }
            if let t = s.battery { Row("Battery", temperature(t)) }
            if let t = s.storage { Row("Storage", temperature(t)) }
            ForEach(s.fans, id: \.id) { f in Row("Fan \(f.id + 1)", "\(Int(f.rpm)) rpm") }
        }
        Section("Power") {
            if let w = model.snapshot.systemWatts { Row("Whole system", watts(w)) }
            if let w = model.snapshot.gpu?.watts { Row("GPU", watts(w)) }
            if let w = model.snapshot.adapterWatts { Row("From power adapter", watts(w)) }
        }
        if !s.all.isEmpty {
            Button(model.showAllSensors ? "Hide individual sensors" : "Show all \(s.all.count) sensors") { model.showAllSensors.toggle() }
                .buttonStyle(.link).font(.system(size: 12))
            if model.showAllSensors {
                ScrollView { VStack(spacing: 5) { ForEach(s.all, id: \.name) { Row($0.name, temperature($0.celsius)) } }.padding(.trailing, 10) }.frame(height: 180)
            }
        }
    }

    @ViewBuilder private var battery: some View {
        if let b = model.snapshot.battery {
            header("\(b.percent)%", b.charging ? "Charging" : b.pluggedIn ? "Plugged in, not charging" : "On battery")
            graph([line(.battery, .mint)], ceiling: 1, Format.percent)
            VStack(spacing: 5) {
                if let m = b.minutesLeft { Row(b.charging ? "Until full" : "Time left", Format.duration(minutes: m)) }
                if let w = b.watts, abs(w) > 0.05 { Row(w > 0 ? "Charging at" : "Drawing", watts(abs(w))) }
                if let a = b.adapterRating { Row("Power adapter", "\(a) W") }
                if let h = b.healthPercent { Row("Maximum capacity", "\(h)%") }
                if let c = b.cycles { Row("Charge cycles", "\(c)") }
                if let t = model.snapshot.sensors.battery { Row("Temperature", temperature(t)) }
            }
            if !b.accessories.isEmpty { Section("Accessories") { ForEach(b.accessories.indices, id: \.self) { Row(b.accessories[$0].name, "\(b.accessories[$0].percent)%") } } }
        }
    }
}

struct ClockPage: View {
    let cities: [String]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(t.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(t.date.formatted(date: .omitted, time: .standard)).font(.system(size: 18, weight: .semibold)).monospacedDigit()
                }
                MonthGrid(today: t.date)
                Section("World clocks") {
                    ForEach(cities, id: \.self) { id in if let zone = TimeZone(identifier: id) { Row(Self.city(id), Self.time(t.date, zone)) } }
                }
            }
        }
    }
    static func city(_ id: String) -> String { (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ") }
    static func time(_ date: Date, _ zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened); style.timeZone = zone
        let hours = Double(zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 3600
        return date.formatted(style) + (hours == 0 ? "" : String(format: "  %+gh", hours))
    }
}

struct MonthGrid: View {
    let today: Date
    var body: some View {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .month, for: today)?.start ?? today
        let days = cal.range(of: .day, in: .month, for: today)?.count ?? 30
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let names = (0..<7).map { cal.veryShortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
            // Negative ids, so the headings can't clash with the days below.
            ForEach(-7..<0, id: \.self) { Text(names[$0 + 7]).foregroundStyle(.secondary) }
            ForEach(0..<(lead + days), id: \.self) { i in
                let day = i - lead + 1, isToday = day == cal.component(.day, from: today)
                Text(day > 0 ? "\(day)" : "").monospacedDigit().foregroundStyle(isToday ? .white : .primary)
                    .frame(width: 24, height: 22).background(isToday ? Color.indigo : .clear, in: .circle)
            }
        }
        .font(.system(size: 11))
    }
}
