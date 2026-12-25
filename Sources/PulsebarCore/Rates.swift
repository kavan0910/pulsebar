/// Turns ever-growing counters into the amount added between readings.
public struct RateCounter: Sendable {
    private var last: UInt64?
    private let wrapsAt4GB: Bool
    /// macOS gives ordinary apps only the low 32 bits of the network counters, so those wrap at 4 GB.
    public init(wrapsAt4GB: Bool = false) { self.wrapsAt4GB = wrapsAt4GB }

    public mutating func advance(to value: UInt64) -> UInt64 {
        defer { last = value }
        guard let last else { return 0 }
        if value >= last { return value - last }
        guard wrapsAt4GB, last < 1 << 32 else { return 0 }
        // A small step across the boundary is a wrap. A large one means the interface was reset.
        let step = (1 << 32) - last + value
        return step < 1 << 31 ? step : 0
    }
}

public struct CoreTicks: Equatable, Sendable {
    public var user: UInt32, system: UInt32, idle: UInt32, nice: UInt32
    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
    /// The kernel's tick counters are 32-bit and wrap, so subtract with wraparound.
    public func since(_ old: CoreTicks) -> (user: Double, system: Double, total: Double) {
        let u = Double(user &- old.user) + Double(nice &- old.nice), s = Double(system &- old.system), i = Double(idle &- old.idle)
        return (u, s, u + s + i)
    }
}
