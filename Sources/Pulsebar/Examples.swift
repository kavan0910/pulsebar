import AppKit
import PulsebarCore

/// Made-up readings for pictures of cases this Mac isn't in. Only `--render` uses these.
enum Examples {
    static func render(from real: Snapshot, _ picture: (Page, String, AppModel, NSAppearance.Name) throws -> Void, _ menuBar: (AppModel, String) throws -> Void) throws {
        func model(_ history: History, _ settings: Settings = Settings(), processes: [ProcessUsage] = many, _ change: (inout Snapshot) -> Void) -> AppModel {
            var s = real
            change(&s)
            let m = AppModel(settings: settings, history: history, persists: false)
            m.show(s, history: history, processes: processes)
            return m
        }

        // An ordinary, healthy Mac with a week behind it.
        let calm = model(week { t in
            let work = 0.12 + 0.1 * sin(t / 5) + (sin(t / 37) > 0.7 ? 0.35 : 0) + 0.05 * sin(t * 1.7)
            return [work, work * 0.4, 0.58 + 0.06 * sin(t / 90), 4e5 * max(0, sin(t / 3)), 9e5 * max(0, sin(t / 7)), 2.4e6 * max(0, sin(t / 11)), 3e5 * max(0, sin(t / 6)), 0.7 + 0.25 * sin(t / 200), 44 + 24 * work, 5 + 14 * work]
        }) { s in
            s.memory?.pressure = .normal; s.sensors.chipAverage = 47; s.sensors.chipHottest = 55
            s.battery = battery(82, plugged: false, minutes: 412)
        }
        for (suffix, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            try picture(.overview, "example-calm-overview-\(suffix)", calm, look)
            calm.pointer.time = 0.6
            try picture(.overview, "example-calm-overview-inspecting-\(suffix)", calm, look)
            for r in HistoryRange.allCases {
                calm.range = r
                try picture(.module(r == .live ? .network : r == .week ? .memory : .cpu), "example-range-\(r.rawValue)-\(suffix)", calm, look)
            }
            calm.range = .live
        }

        // Everything wrong at once, with the longest text each place has to hold.
        var tight = Settings(); tight.fahrenheit = true
        tight.cities = ["America/Argentina/ComodRivadavia", "Pacific/Kiritimati", "Asia/Kathmandu", "America/New_York", "Europe/London", "Asia/Kolkata", "Pacific/Pago_Pago"]
        let bad = model(week { t in [0.97, 1, 0.99, 6.9e9, 9.96e9, 1.2e9, 9.99e8, 0.03 + 0.3 * max(0, -t / 5000), 104 + sin(t), 118] }, tight) { s in
            s.cpu?.user = 0.91; s.cpu?.system = 0.09; s.cpu?.loadAverage = [128.4, 96.2, 54.9]; s.cpu?.uptime = 86400 * 214
            s.cpu?.cores = (0..<28).map { .init(id: $0, cluster: $0 < 8 ? "Efficiency" : "Performance", load: $0 % 5 == 0 ? 0.4 : 1) }
            s.gpu?.device = 1; s.gpu?.watts = 88.4
            s.memory?.pressure = .critical; s.memory?.app = 11 << 30; s.memory?.wired = 3 << 30; s.memory?.compressed = 2 << 30; s.memory?.cached = 300 << 20; s.memory?.swapUsed = 61 << 30; s.memory?.swapTotal = 64 << 30
            s.disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 494_332_366_848, available: 3_100_000_000), .init(name: "Film archive with a very long volume name 2019 to 2026", path: "/Volumes/A", total: 16_000_000_000_000, available: 4_200_000_000_000), .init(name: "USB", path: "/Volumes/B", total: 64_000_000_000, available: 0)]
            s.disk.readRate = 6.9e9; s.disk.writeRate = 9.96e9
            s.network.downRate = 1.2e9; s.network.upRate = 9.99e8; s.network.sessionDown = 999_000_000_000; s.network.sessionUp = 88_800_000_000; s.network.address = "192.168.200.201"; s.network.wifiSignal = -84; s.network.vpnActive = true
            s.sensors.chipAverage = 104; s.sensors.chipHottest = 113; s.sensors.fans = []
            s.systemWatts = 118.4; s.adapterWatts = nil
            s.battery = battery(3, plugged: false, minutes: 7)
            s.battery?.accessories = [.init(name: "Magic Keyboard with Touch ID and Numeric Keypad", percent: 8), .init(name: "Magic Mouse", percent: 100)]
        }
        for p in bad.pages() { try picture(p, "example-critical-\(p.title.lowercased())", bad, p == .overview ? .darkAqua : .aqua) }
        try picture(.overview, "example-critical-overview-light", bad, .aqua)
        try menuBar(bad, "example-critical-menubar")

        bad.showAllSensors = true
        try picture(.module(.sensors), "example-critical-sensors-expanded", bad, .darkAqua)

        // Little to show: a desktop with no battery, no network, no sensors and no GPU, just after launch.
        let bare = model(History(), processes: []) { s in s = Snapshot() }
        for p in bare.pages() { try picture(p, "example-first-launch-\(p.title.lowercased())", bare, .darkAqua) }
        let offline = model(week { t in t > -40 && t < -25 ? [Double?](repeating: nil, count: 10) : [0.2, 0.1, 0.5, 0, 0, 0, 0, nil, 45, 9] }) { s in
            s.battery = nil; s.network.interface = nil; s.network.address = nil; s.network.wifiSignal = nil; s.network.wifiLinkRate = nil; s.network.vpnActive = false; s.network.downRate = 0; s.network.upRate = 0
        }
        try picture(.overview, "example-desktop-offline-overview", offline, .aqua)
        try picture(.module(.network), "example-desktop-offline-network", offline, .aqua)
        offline.range = .hour
        try picture(.module(.cpu), "example-gap-cpu", offline, .darkAqua)

        // Increase Contrast.
        Theme.increasesContrast = true
        defer { Theme.increasesContrast = false }
        try picture(.overview, "example-contrast-overview-dark", bad, .darkAqua)
        try picture(.module(.memory), "example-contrast-memory-light", bad, .aqua)
    }

    private static func battery(_ percent: Int, plugged: Bool, minutes: Int?) -> BatteryReading? {
        var b = BatteryReading(registry: ["CurrentCapacity": percent, "MaxCapacity": 100, "Voltage": 12000, "Amperage": plugged ? 2000 : -900, "CycleCount": 24, "ExternalConnected": plugged,
                                          "BatteryData": ["DesignCapacity": 4629, "NominalChargeCapacity": 4512]])
        b?.minutesLeft = minutes
        return b
    }

    private static let many: [ProcessUsage] = [
        .init(id: 900_001, name: "Google Chrome Helper (Renderer) with an exceptionally long process name", cpu: 1284.6, memory: 11_811_160_064, inRate: 9.99e8, outRate: 8.88e8),
        .init(id: 900_002, name: "Xcode", cpu: 96.4, memory: 4_509_715_660, inRate: 4.1e6, outRate: 9.2e5),
        .init(id: 900_003, name: "WindowServer", cpu: 12.8, memory: 1_181_116_006, inRate: 41_000, outRate: 120),
        .init(id: 900_004, name: "com.apple.WebKit.WebContent", cpu: 4.1, memory: 734_003_200, inRate: 900, outRate: 40),
        .init(id: 900_005, name: "日本語の名前を持つアプリ", cpu: 0.3, memory: 52_428_800, inRate: 10, outRate: 0),
    ]

    /// Seven days of minutes, then four minutes of live readings. `t` is minutes from now, negative in the past; live moves faster.
    private static func week(_ values: (Double) -> [Double?]) -> History {
        var h = History()
        let now = Date()
        for m in stride(from: -10_000, to: -5, by: 1) { h.add(values(Double(m)), at: now.addingTimeInterval(Double(m) * 60)) }
        for i in 0..<120 { h.add(values(Double(i - 120)), at: now.addingTimeInterval(Double(i - 119) * 2)) }
        return h
    }
}
