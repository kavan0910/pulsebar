import Foundation

/// One reading of the whole machine. A nil field means this Mac doesn't report it.
public struct Snapshot: Codable, Sendable {
    public var date = Date()
    public var cpu: CPUReading?
    public var gpu: GPUReading?
    public var memory: MemoryReading?
    public var disk = DiskReading()
    public var network = NetworkReading()
    public var battery: BatteryReading?
    public var sensors = SensorReading()
    public var systemWatts: Double?
    public var adapterWatts: Double?
    public init() {}
}

public struct CPUReading: Codable, Sendable {
    public struct Core: Codable, Sendable {
        public var id: Int, cluster: String, load: Double
        public init(id: Int, cluster: String, load: Double) { self.id = id; self.cluster = cluster; self.load = load }
    }
    public var user: Double, system: Double
    public var total: Double { user + system }
    public var cores: [Core]
    public var loadAverage: [Double]
    public var uptime: TimeInterval
}

public struct GPUReading: Codable, Sendable {
    public var name: String, coreCount: Int?
    public var device: Double, renderer: Double?, tiler: Double?
    public var memoryBytes: UInt64?
    public var watts: Double?
}

public struct MemoryReading: Codable, Sendable {
    public enum Pressure: Int, Codable, Sendable { case normal = 1, warning = 2, critical = 4 }
    public var total: UInt64, app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64
    public var swapUsed: UInt64, swapTotal: UInt64
    public var pressure: Pressure
    public var used: UInt64 { app + wired + compressed }
    public var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

public struct Volume: Codable, Sendable {
    public var name: String, path: String, total: Int64, available: Int64
    public init(name: String, path: String, total: Int64, available: Int64) { self.name = name; self.path = path; self.total = total; self.available = available }
    public var usedFraction: Double { total <= 0 ? 0 : Double(total - available) / Double(total) }
}

public struct DiskReading: Codable, Sendable {
    public var volumes: [Volume] = []
    public var readRate = 0.0, writeRate = 0.0
}

public struct NetworkReading: Codable, Sendable {
    public var downRate = 0.0, upRate = 0.0
    public var interface: String?, address: String?
    public var wifiSignal: Int?, wifiLinkRate: Double?
    public var vpnActive = false
    /// Bytes since Pulsebar started.
    public var sessionDown: UInt64 = 0, sessionUp: UInt64 = 0
}

public struct BatteryReading: Codable, Sendable {
    public struct Accessory: Codable, Sendable {
        public var name: String, percent: Int
        public init(name: String, percent: Int) { self.name = name; self.percent = percent }
    }
    public var percent: Int, charging: Bool, pluggedIn: Bool
    public var minutesLeft: Int?
    public var cycles: Int?, healthPercent: Int?
    /// Positive while charging, negative while discharging.
    public var watts: Double?
    public var adapterRating: Int?
    public var accessories: [Accessory] = []
}

public struct SensorReading: Codable, Sendable {
    public struct Temperature: Codable, Sendable {
        public var name: String, celsius: Double
        public init(name: String, celsius: Double) { self.name = name; self.celsius = celsius }
    }
    public struct Fan: Codable, Sendable { public var id: Int; public var rpm: Double; public var max: Double? }
    public var chipAverage: Double?, chipHottest: Double?, battery: Double?, storage: Double?
    public var all: [Temperature] = []
    public var fans: [Fan] = []
}

public struct ProcessUsage: Codable, Sendable, Identifiable {
    public var id: Int32, name: String
    public var cpu = 0.0, memory: UInt64 = 0
    /// Bytes per second: network in/out, or disk read/write.
    public var inRate = 0.0, outRate = 0.0
    public init(id: Int32, name: String, cpu: Double = 0, memory: UInt64 = 0, inRate: Double = 0, outRate: Double = 0) {
        self.id = id; self.name = name; self.cpu = cpu; self.memory = memory; self.inRate = inRate; self.outRate = outRate
    }
}
