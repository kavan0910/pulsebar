import PulsebarCore
import SwiftUI

/// The detail pages. Each leads with one figure and what it means.
struct PageView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.page {
            case .overview: Overview(model: model)
            case .module(.cpu): cpu
            case .module(.gpu): gpu
            case .module(.memory): memory
            case .module(.disk): disk
            case .module(.network): network
            case .module(.sensors): sensors
            case .module(.battery): battery
            case .module(.clock): ClockPage(model: model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    static func temperature(_ c: Double, _ model: AppModel) -> String { Format.temperature(c, fahrenheit: model.settings.fahrenheit) }
    static func watts(_ w: Double) -> String { abs(w) < 0.0995 ? "\(Int((w * 1000).rounded())) mW" : String(format: abs(w) < 0.95 ? "%.2f W" : abs(w) < 99.95 ? "%.1f W" : "%.0f W", w) }
    static func batteryState(_ b: BatteryReading) -> String {
        b.charging ? "Charging" : !b.pluggedIn ? "On battery" : b.percent >= 99 ? "Fully charged" : "Plugged in"
    }
    private func degrees(_ c: Double) -> String { Self.temperature(c, model) }
    private func load(_ v: Double?) -> String { switch v ?? 0 { case ..<0.05: "Idle"; case ..<0.4: "Light load"; case ..<0.75: "Moderate load"; default: "Heavy load" } }
    private func missing(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).frame(height: 500)
    }

    @ViewBuilder private var cpu: some View {
        if let c = model.snapshot.cpu {
            Hero(title: model.finding(.cpu)?.title ?? load(model.recent(.cpu)), detail: "\(c.cores.count) cores, on for \(Format.duration(minutes: Int(c.uptime / 60)))", finding: model.finding(.cpu)) { BigFigure(Format.percent(c.total)) }
            DetailGraph(model: model, name: "CPU load", up: .cpu, ceiling: 1, format: Format.percent)
            Cores(cores: c.cores)
            Facts([
                Fact("Apps", Format.percent(c.user), help: "Work done by apps and other programs"),
                Fact("System", Format.percent(c.system), help: "Work done by macOS itself"),
                Fact("Load average", c.loadAverage.map { String(format: $0 < 9.95 ? "%.1f" : "%.0f", $0) }.joined(separator: "  "), help: "Processes wanting a core, averaged over 1, 5 and 15 minutes"),
            ])
            ProcessList(title: "Busiest processes", items: model.topCPU, isMeasured: model.measured.contains(.cpu), empty: "Nothing is busy", note: "100% is one full core",
                        weight: \.cpu, values: { [String(format: "%.1f%%", $0.cpu)] })
        } else { missing("Taking a first reading", "CPU load is measured between two readings, a couple of seconds apart.") }
    }

    @ViewBuilder private var gpu: some View {
        if let g = model.snapshot.gpu {
            Hero(title: load(model.recent(.gpu)), detail: [g.name, g.coreCount.map { "\($0) GPU cores" }].compactMap(\.self).joined(separator: ", ")) { BigFigure(Format.percent(g.device)) }
            DetailGraph(model: model, name: "GPU load", up: .gpu, ceiling: 1, height: 300, format: Format.percent)
            Facts([
                g.renderer.map { Fact("Shading", Format.percent($0), help: "The renderer: working out the colour of each pixel") },
                g.tiler.map { Fact("Geometry", Format.percent($0), help: "The tiler: working out where shapes land on screen") },
                g.watts.map { Fact("Power", Self.watts($0)) },
                g.memoryBytes.map { Fact("Memory", Format.memory($0), help: "In use, and shared with the rest of the Mac") },
            ])
        } else { missing("No GPU reading", "This Mac doesn't report how busy its graphics are.") }
    }

    @ViewBuilder private var memory: some View {
        if let m = model.snapshot.memory {
            let total = Double(max(m.total, 1)), f = model.finding(.memory)
            Hero(title: f?.title ?? "Enough memory", detail: "\(Format.memory(m.used)) of \(Format.memory(m.total)) in use", finding: f) { BigFigure(Format.percent(m.usedFraction)) }
            DetailGraph(model: model, name: "Memory in use", up: .memory, ceiling: 1, height: 96, format: Format.percent)
            VStack(alignment: .leading, spacing: 10) {
                Meter(parts: [(Double(m.app) / total, Theme.signal), (Double(m.wired) / total, Theme.counter), (Double(m.compressed) / total, Theme.quiet)])
                Facts([
                    Fact("Apps", Format.memory(m.app), color: Theme.signal),
                    Fact("Wired", Format.memory(m.wired), help: "Needed by macOS, and can't be compressed or moved to disk", color: Theme.counter),
                    Fact("Compressed", Format.memory(m.compressed), help: "Squeezed to make room for more", color: Theme.quiet),
                    Fact("Pressure", f == nil ? "Normal" : m.pressure == .critical ? "Critical" : "High", help: "macOS's own measure of whether memory is running short", level: f?.level),
                    Fact("Cached files", Format.memory(m.cached), help: "Kept for speed, and given up when apps need it"),
                    Fact("Swap", Format.memory(m.swapUsed), help: "Memory moved to disk. macOS has set aside \(Format.memory(m.swapTotal))"),
                ])
            }
            ProcessList(title: "Using the most memory", items: model.topMemory, isMeasured: model.measured.contains(.memory), empty: "No processes to show", weight: { Double($0.memory) }, values: { [Format.memory($0.memory)] })
        } else { missing("No memory reading", "macOS didn't report memory use.") }
    }

    @ViewBuilder private var disk: some View {
        let d = model.snapshot.disk, f = model.finding(.disk), main = d.volumes.first { $0.path == "/" } ?? d.volumes.first
        if let v = main {
            let parts = Format.storage(Double(v.available)).split(separator: " ")
            Hero(title: f?.title ?? "Plenty of space", detail: "Free of \(Format.storage(Double(v.total))) on \(v.name)", finding: f) { BigFigure(String(parts[0]), unit: String(parts[1])) }
        } else { Hero(title: "No disks found", detail: "macOS didn't report any volumes") { EmptyView() } }
        DetailGraph(model: model, name: "Disk activity", up: .diskRead, down: .diskWrite, colors: .disk, floor: 1e6, format: Format.rate)
        Facts([
            Fact("Reading", Format.rate(d.readRate), color: Theme.signal),
            Fact("Writing", Format.rate(d.writeRate), color: Theme.counter),
        ])
        if !d.volumes.isEmpty {
            VStack(spacing: 10) {
                ForEach(d.volumes, id: \.path) { v in
                    VStack(spacing: 5) {
                        HStack {
                            Text(v.name).foregroundStyle(Theme.ink).truncationMode(.middle)
                            Spacer(minLength: 12)
                            Text("\(Format.percent(v.usedFraction)) full").foregroundStyle(Theme.quiet).monospacedDigit().layoutPriority(1)
                        }
                        .font(.system(size: 12)).lineLimit(1)
                        Meter(parts: [(v.usedFraction, v.path == "/" && f != nil ? Theme.color(f?.level) : Theme.signal)])
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        ProcessList(title: "Your busiest processes", items: model.topDisk, isMeasured: model.measured.contains(.disk), empty: "Nothing is using the disk right now",
                    weight: { $0.inRate + $0.outRate }, values: { [Format.rate($0.inRate), Format.rate($0.outRate)] }, columns: ["Read", "Write"])
    }

    @ViewBuilder private var network: some View {
        let n = model.snapshot.network, connected = n.interface != nil
        Hero(title: connected ? (n.wifiSignal == nil ? "Connected" : "Connected over Wi-Fi") : "Not connected",
             detail: !connected ? "No network is reachable" : [n.wifiSignal.map(Self.signal), n.vpnActive ? "VPN is on" : nil].compactMap(\.self).joined(separator: ", ")) {
            VStack(alignment: .trailing, spacing: 0) { direction("↑", "Upload", Theme.counter, n.upRate); direction("↓", "Download", Theme.signal, n.downRate) }
        }
        DetailGraph(model: model, name: "Network", up: .netUp, down: .netDown, colors: .network, floor: 1e5, height: 132, format: Format.rate)
        Facts([
            Fact("Downloaded", Format.storage(Double(n.sessionDown)), help: "Since Pulsebar opened"),
            Fact("Uploaded", Format.storage(Double(n.sessionUp)), help: "Since Pulsebar opened"),
            n.address.map { Fact("Local address", $0) },
            n.wifiSignal.map { Fact("Signal", "\($0) dBm", help: "Closer to zero is stronger") },
            n.wifiLinkRate.map { Fact("Link speed", "\(Int($0)) Mbps", help: "The most this Wi-Fi connection can carry") },
        ])
        ProcessList(title: "Busiest processes", items: model.topNetwork, isMeasured: model.measured.contains(.network), empty: "No traffic right now",
                    weight: { $0.inRate + $0.outRate }, values: { [Format.rate($0.inRate), Format.rate($0.outRate)] }, columns: ["Down", "Up"])
    }
    private func direction(_ arrow: String, _ name: String, _ color: Color, _ v: Double) -> some View {
        HStack(spacing: 5) { Text(arrow).foregroundStyle(color).accessibilityLabel(name); Text(Format.rate(v)).foregroundStyle(Theme.ink) }.font(Theme.figure(19))
    }
    private static func signal(_ dBm: Int) -> String { dBm >= -60 ? "Strong signal" : dBm >= -72 ? "Fair signal" : "Weak signal" }

    @ViewBuilder private var sensors: some View {
        let s = model.snapshot.sensors, f = model.finding(.temperature), power = model.snapshot.systemWatts
        if let t = s.chipAverage {
            Hero(title: f?.title ?? "Normal temperature", detail: "Chip average" + (s.chipHottest.map { ", hottest spot \(degrees($0))" } ?? ""), finding: f) { BigFigure(degrees(t), unit: model.settings.fahrenheit ? "F" : "C") }
            DetailGraph(model: model, name: "Chip temperature", up: .temperature, ceiling: 110, limit: model.settings.alerts.temperatureCelsius, format: degrees)
        } else if power == nil { missing("No sensor readings", "This Mac or this version of macOS doesn't share its temperatures.") }
        else { Hero(title: "No temperature reading", detail: "This Mac doesn't share it") { EmptyView() } }
        Facts([s.battery.map { Fact("Battery", degrees($0)) }, s.storage.map { Fact("Storage", degrees($0)) }] + s.fans.map { Fact("Fan \($0.id + 1)", "\(Int($0.rpm)) rpm") })
        if let w = power {
            DetailGraph(model: model, name: "Power, whole Mac", up: .power, floor: 20, height: 64, showsRanges: false, format: Self.watts)
            Facts([Fact("Whole Mac", Self.watts(w)), model.snapshot.gpu?.watts.map { Fact("GPU", Self.watts($0)) }, model.snapshot.adapterWatts.map { Fact("From the adapter", Self.watts($0)) }])
        }
        if !s.all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                PillButton(id: "sensors", pointer: model.pointer) { model.showAllSensors.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(model.showAllSensors ? 90 : 0))
                        Text("All \(s.all.count) sensors").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Theme.ink).padding(.horizontal, 6).frame(height: 24)
                }
                .padding(.leading, -6).accessibilityValue(model.showAllSensors ? "Expanded" : "Collapsed")
                if model.showAllSensors {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 2), spacing: 6) {
                        ForEach(s.all, id: \.name) { t in
                            HStack { Text(t.name).foregroundStyle(Theme.quiet); Spacer(minLength: 6); Text(degrees(t.celsius)).foregroundStyle(Theme.ink).monospacedDigit() }
                                .font(.system(size: 11)).lineLimit(1).accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var battery: some View {
        if let b = model.snapshot.battery {
            let f = model.finding(.battery)
            Hero(title: f?.title ?? Self.batteryState(b),
                 detail: b.minutesLeft.map { "About \(Format.duration(minutes: $0)) \(b.charging ? "until full" : "left")" } ?? (b.pluggedIn ? "Running from the adapter" : "Working out the time left"), finding: f) { BigFigure("\(b.percent)", unit: "%") }
            DetailGraph(model: model, name: "Battery level", up: .battery, ceiling: 1, height: b.accessories.isEmpty ? 290 : 190, format: Format.percent)
            Facts([
                b.watts.flatMap { abs($0) > 0.05 ? Fact($0 > 0 ? "Charging at" : "Drawing", Self.watts(abs($0))) : nil },
                b.adapterRating.map { Fact("Adapter", "\($0) W", help: "The most your adapter can supply") },
                b.healthPercent.map { Fact("Health", "\($0)%", help: "How much it holds compared with when it was new") },
                b.cycles.map { Fact("Charge cycles", "\($0)") },
                model.snapshot.sensors.battery.map { Fact("Temperature", degrees($0)) },
            ])
            if !b.accessories.isEmpty {
                Titled("Accessories") {
                    ForEach(b.accessories.indices, id: \.self) { i in
                        let a = b.accessories[i]
                        VStack(spacing: 5) {
                            HStack { Text(a.name).truncationMode(.middle); Spacer(minLength: 12); Text("\(a.percent)%").monospacedDigit() }.font(.system(size: 12)).lineLimit(1).foregroundStyle(Theme.ink)
                            Meter(parts: [(Double(a.percent) / 100, Theme.signal)])
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } else { missing("No battery", "This Mac runs from mains power.") }
    }
}

/// One upright bar per core, grouped by kind. Every core is the same width.
private struct Cores: View {
    let cores: [CPUReading.Core]
    var body: some View {
        let groups = Dictionary(grouping: cores, by: \.cluster).sorted { $0.key > $1.key }
        let gap: CGFloat = cores.count > 16 ? 2 : 4, between: CGFloat = 16
        GeometryReader { g in
            let w = (g.size.width - between * CGFloat(groups.count - 1) - gap * CGFloat(cores.count - groups.count)) / CGFloat(max(cores.count, 1))
            HStack(alignment: .top, spacing: between) {
                ForEach(groups, id: \.key) { name, cores in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: gap) {
                            ForEach(cores, id: \.id) { core in
                                RoundedRectangle(cornerRadius: min(5, w / 2)).fill(Theme.track)
                                    .overlay(alignment: .bottom) { RoundedRectangle(cornerRadius: min(5, w / 2)).fill(Theme.signal).frame(height: core.load < 0.005 ? 0 : max(3, 40 * core.load)) }
                                    .clipShape(.rect(cornerRadius: min(5, w / 2)))
                                    .frame(width: w, height: 40).help("Core \(core.id + 1): \(Format.percent(core.load))")
                                    .accessibilityElement().accessibilityLabel("\(name) core \(core.id + 1)").accessibilityValue(Format.percent(core.load))
                            }
                        }
                        Text(name == "Cores" ? "\(cores.count) cores" : "\(cores.count) \(name)").font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1).fixedSize()
                    }
                }
            }
        }
        .frame(height: 60)
    }
}

struct ClockPage: View {
    @Bindable var model: AppModel
    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { t in
            VStack(alignment: .leading, spacing: 16) {
                Hero(title: t.date.formatted(.dateTime.weekday(.wide)), detail: t.date.formatted(.dateTime.day().month(.wide)) + ", week \(Calendar.current.component(.weekOfYear, from: t.date))") {
                    Text(t.date.formatted(date: .omitted, time: .standard)).font(Theme.figure(30)).tracking(-0.4)
                }
                MonthGrid(today: t.date, model: model)
                Titled("World clocks") {
                    if model.settings.cities.isEmpty { Text("Add cities in Settings, under Clocks.").font(.system(size: 12)).foregroundStyle(Theme.quiet) }
                    VStack(spacing: 0) {
                        ForEach(model.settings.cities, id: \.self) { id in if let zone = TimeZone(identifier: id) { WorldClock(name: Self.city(id), zone: zone, now: t.date) } }
                    }
                }
            }
        }
    }
    static func city(_ id: String) -> String { (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ") }
}

private struct WorldClock: View {
    let name: String, zone: TimeZone, now: Date
    var body: some View {
        var cal = Calendar.current; let _ = cal.timeZone = zone
        let hour = cal.component(.hour, from: now), day = (6..<18).contains(hour)
        HStack(spacing: 8) {
            Image(systemName: day ? "sun.max" : "moon").font(.system(size: 12)).frame(width: 18).foregroundStyle(Theme.quiet).accessibilityLabel(day ? "Day" : "Night")
            Text(name).font(.system(size: 13)).foregroundStyle(Theme.ink)
            Text(difference(cal)).font(.system(size: 11)).foregroundStyle(Theme.quiet)
            Spacer(minLength: 8)
            Text(time).font(Theme.figure(15)).foregroundStyle(Theme.ink)
        }
        .lineLimit(1).frame(height: 30).accessibilityElement(children: .combine)
    }
    private var time: String { var s = Date.FormatStyle(date: .omitted, time: .shortened); s.timeZone = zone; return now.formatted(s) }
    private func difference(_ there: Calendar) -> String {
        let h = Double(zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 3600
        let here = Calendar.current.dateComponents([.year, .month, .day], from: now), other = there.dateComponents([.year, .month, .day], from: now)
        let day = here == other ? "" : h > 0 ? ", tomorrow" : ", yesterday"
        return h == 0 ? "Same time" : "\(abs(h).formatted()) h \(h > 0 ? "ahead" : "behind")\(day)"
    }
}

private struct MonthGrid: View {
    let today: Date
    let model: AppModel
    var body: some View {
        let cal = Calendar.current
        let month = cal.date(byAdding: .month, value: model.monthOffset, to: cal.dateInterval(of: .month, for: today)?.start ?? today) ?? today
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let names = (0..<7).map { cal.shortStandaloneWeekdaySymbols[($0 + cal.firstWeekday - 1) % 7] }
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if model.monthOffset != 0 {
                    PillButton(id: "today", pointer: model.pointer) { model.monthOffset = 0 } label: { Text("Today").font(.system(size: 11)).foregroundStyle(Theme.signal).padding(.horizontal, 8).frame(height: 24) }
                }
                arrow("chevron.left", "Previous month", -1)
                arrow("chevron.right", "Next month", 1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                // Negative ids, so the headings can't clash with the days below.
                ForEach(-7..<0, id: \.self) { Text(names[$0 + 7]).font(.system(size: 10)).foregroundStyle(Theme.quiet).frame(height: 18) }
                // Always six weeks, so the page keeps its height from month to month.
                ForEach(0..<42, id: \.self) { i in
                    let day = i - lead + 1, isToday = model.monthOffset == 0 && day == cal.component(.day, from: today)
                    Text((1...days).contains(day) ? "\(day)" : "").font(Theme.figure(12, isToday ? .semibold : .regular)).foregroundStyle(isToday ? Theme.page : Theme.ink)
                        .frame(width: 30, height: 30).background(isToday ? Theme.signal : .clear, in: .rect(cornerRadius: 8))
                        .accessibilityHidden(!(1...days).contains(day)).accessibilityLabel(isToday ? "\(day), today" : "\(day)")
                }
            }
        }
    }
    private func arrow(_ symbol: String, _ name: String, _ by: Int) -> some View {
        PillButton(id: name, pointer: model.pointer) { model.monthOffset += by } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet).frame(width: 28, height: 24)
        }
        .help(name).accessibilityLabel(name)
    }
}
