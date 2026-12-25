import Foundation

public struct AlertSettings: Codable, Equatable, Sendable {
    public var cpuOn = false, cpuPercent = 90.0
    public var memoryOn = false
    public var temperatureOn = false, temperatureCelsius = 95.0
    public var diskOn = false, diskFreeGB = 20.0
    public var batteryOn = false, batteryPercent = 15.0
    public init() {}
    public var anyOn: Bool { cpuOn || memoryOn || temperatureOn || diskOn || batteryOn }
}

public struct Alert: Equatable, Sendable { public var id: String, title: String, body: String }

/// Fires once when a condition has held long enough, then stays quiet until it has clearly recovered.
public struct AlertEngine: Sendable {
    private var since: [String: Date] = [:]
    private var fired: Set<String> = []
    public init() {}

    public mutating func check(_ s: Snapshot, _ a: AlertSettings, fahrenheit: Bool = false) -> [Alert] {
        var out: [Alert] = []
        if let cpu = s.cpu {
            let p = cpu.total * 100
            step("cpu", on: a.cpuOn, bad: p >= a.cpuPercent, ok: p < a.cpuPercent - 10, hold: 30, at: s.date, &out) {
                ("CPU is busy", "Load has been above \(Int(a.cpuPercent))% for 30 seconds.") }
        }
        if let m = s.memory {
            step("memory", on: a.memoryOn, bad: m.pressure != .normal, ok: m.pressure == .normal, hold: 10, at: s.date, &out) {
                ("Memory is under pressure", "\(Format.memory(m.used)) of \(Format.memory(m.total)) in use, plus \(Format.memory(m.swapUsed)) of swap.") }
        }
        if let t = s.sensors.chipAverage {
            step("temperature", on: a.temperatureOn, bad: t >= a.temperatureCelsius, ok: t < a.temperatureCelsius - 5, hold: 10, at: s.date, &out) {
                ("Chip is running hot", "The average chip temperature is \(Format.temperature(t, fahrenheit: fahrenheit)).") }
        }
        if let v = s.disk.volumes.first(where: { $0.path == "/" }) {
            let free = Double(v.available) / 1e9
            step("disk", on: a.diskOn, bad: free < a.diskFreeGB, ok: free > a.diskFreeGB + 2, hold: 0, at: s.date, &out) {
                ("Disk is almost full", "\(v.name) has \(Format.storage(Double(v.available))) left.") }
        }
        if let b = s.battery {
            let p = Double(b.percent)
            step("battery", on: a.batteryOn, bad: p <= a.batteryPercent && !b.pluggedIn, ok: b.pluggedIn || p > a.batteryPercent + 2, hold: 0, at: s.date, &out) {
                ("Battery is low", "\(b.percent)% left.") }
        }
        return out
    }

    private mutating func step(_ id: String, on: Bool, bad: Bool, ok: Bool, hold: TimeInterval, at now: Date, _ out: inout [Alert], _ text: () -> (String, String)) {
        guard on else { since[id] = nil; fired.remove(id); return }
        if ok { fired.remove(id) }
        guard bad else { since[id] = nil; return }
        let start = since[id] ?? now
        since[id] = start
        if !fired.contains(id), now.timeIntervalSince(start) >= hold {
            fired.insert(id)
            let (title, body) = text()
            out.append(Alert(id: id, title: title, body: body))
        }
    }
}
