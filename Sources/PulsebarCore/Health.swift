import Foundation

/// Something worth the reader's attention, worst first.
public struct Finding: Equatable, Sendable {
    public enum Kind: Sendable { case memory, temperature, disk, battery, cpu }
    /// Busy is normal work, not a fault.
    public enum Level: Int, Comparable, Sendable {
        case busy, notice, urgent
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }
    public var kind: Kind, level: Level
    /// A full sentence for the verdict, and a couple of words for tight spots.
    public var title: String, short: String
}

public enum Health {
    /// Uses the same limits as the alerts, whether or not those are switched on.
    /// `cpu` and `temperature` are recent averages, so one spike doesn't change the verdict.
    public static func findings(_ s: Snapshot, limits: AlertSettings, cpu: Double?, temperature: Double?) -> [Finding] {
        var out: [Finding] = []
        switch s.memory?.pressure {
        case .critical: out.append(.init(kind: .memory, level: .urgent, title: "Memory is almost used up", short: "Critical"))
        case .warning: out.append(.init(kind: .memory, level: .notice, title: "Memory is running low", short: "Running low"))
        case .normal, nil: break
        }
        if let t = temperature, t >= limits.temperatureCelsius {
            let far = t >= limits.temperatureCelsius + 10
            out.append(.init(kind: .temperature, level: far ? .urgent : .notice, title: far ? "The chip is very hot" : "The chip is running hot", short: far ? "Very hot" : "Hot"))
        }
        if let v = s.disk.volumes.first(where: { $0.path == "/" }) {
            let free = Double(v.available) / 1e9
            if free < limits.diskFreeGB {
                let nearly = free < limits.diskFreeGB / 4
                out.append(.init(kind: .disk, level: nearly ? .urgent : .notice, title: nearly ? "The disk is almost full" : "Disk space is running low", short: nearly ? "Almost full" : "Low space"))
            }
        }
        if let b = s.battery, !b.pluggedIn, Double(b.percent) <= limits.batteryPercent {
            let nearly = Double(b.percent) <= limits.batteryPercent / 2
            out.append(.init(kind: .battery, level: nearly ? .urgent : .notice, title: nearly ? "The battery is almost empty" : "The battery is low", short: nearly ? "Almost empty" : "Low"))
        }
        if let c = cpu, c * 100 >= limits.cpuPercent { out.append(.init(kind: .cpu, level: .busy, title: "Working hard", short: "Working hard")) }
        return out.enumerated().sorted { ($0.element.level, -$0.offset) > ($1.element.level, -$1.offset) }.map(\.element)
    }
}
