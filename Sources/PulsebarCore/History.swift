import Foundation

/// Raw values index into saved history, so only ever append cases.
public enum Metric: Int, CaseIterable, Sendable {
    case cpu, gpu, memory, diskRead, diskWrite, netDown, netUp, battery, temperature, power
}

public enum HistoryRange: String, CaseIterable, Sendable {
    case live = "Live", hour = "1h", day = "24h", week = "7d"
    /// Bucket count and minutes per bucket.
    public var shape: (count: Int, minutes: Int) {
        switch self { case .live: (120, 0); case .hour: (60, 1); case .day: (144, 10); case .week: (168, 60) }
    }
}

public struct History: Sendable {
    public struct Minute: Codable, Sendable { var t: Int; var v: [Double?] }
    static let keepMinutes = 7 * 1440
    public private(set) var minutes: [Minute]
    private var live: [[Double?]] = []
    /// When each live reading was taken, oldest first.
    public private(set) var liveDates: [Date] = []
    private var current: Int?
    private var sums = [Double](repeating: 0, count: Metric.allCases.count)
    private var counts = [Int](repeating: 0, count: Metric.allCases.count)

    public init(minutes: [Minute] = []) { self.minutes = minutes }

    public mutating func add(_ s: Snapshot) {
        let values: [Double?] = Metric.allCases.map { m in
            switch m {
            case .cpu: s.cpu?.total
            case .gpu: s.gpu?.device
            case .memory: s.memory?.usedFraction
            case .diskRead: s.disk.readRate
            case .diskWrite: s.disk.writeRate
            case .netDown: s.network.downRate
            case .netUp: s.network.upRate
            case .battery: s.battery.map { Double($0.percent) / 100 }
            case .temperature: s.sensors.chipAverage
            case .power: s.systemWatts
            }
        }
        add(values, at: s.date)
    }

    public mutating func add(_ values: [Double?], at date: Date) {
        // After sleep the older readings are no longer live, and drawing them side by side would hide the gap.
        if let last = liveDates.last, !(0...30).contains(date.timeIntervalSince(last)) { live = []; liveDates = [] }
        live.append(values); liveDates.append(date)
        if live.count > 120 { live.removeFirst(live.count - 120); liveDates.removeFirst(liveDates.count - 120) }
        let minute = Int(date.timeIntervalSince1970 / 60)
        if let current, current != minute { closeMinute(current) }
        current = minute
        for (i, v) in values.enumerated() { if let v { sums[i] += v; counts[i] += 1 } }
    }

    private var averages: [Double?] { zip(sums, counts).map { $1 == 0 ? nil : ($0 / Double($1) * 10000).rounded() / 10000 } }

    private mutating func closeMinute(_ t: Int) {
        let averages = averages
        // The clock can be set backwards; keep the list ordered by dropping what it overlaps.
        while let last = minutes.last, last.t >= t { minutes.removeLast() }
        minutes.append(Minute(t: t, v: averages))
        if minutes.count > Self.keepMinutes { minutes.removeFirst(minutes.count - Self.keepMinutes) }
        for i in sums.indices { sums[i] = 0; counts[i] = 0 }
    }

    /// Oldest first and fixed length. Gaps, such as while asleep, are nil.
    public func series(_ metric: Metric, _ range: HistoryRange, now: Date = Date()) -> [Double?] {
        let (count, width) = range.shape, i = metric.rawValue
        if range == .live { return Array(repeating: nil, count: count - live.count) + live.map { $0[i] } }
        var sum = [Double](repeating: 0, count: count), n = [Int](repeating: 0, count: count)
        let nowMinute = Int(now.timeIntervalSince1970 / 60)
        // Include the minute still being measured, so the graph runs right up to now.
        for m in (current.map { [Minute(t: $0, v: averages)] } ?? []) + minutes.reversed() {
            let bucket = count - 1 - (nowMinute - m.t) / width
            if bucket < 0 { break }
            guard bucket < count, i < m.v.count, let v = m.v[i] else { continue }
            sum[bucket] += v; n[bucket] += 1
        }
        return zip(sum, n).map { $1 == 0 ? nil : $0 / Double($1) }
    }

    /// The start of each bucket in `series`, for every range but live.
    public static func bucketDate(_ i: Int, _ range: HistoryRange, now: Date = Date()) -> Date {
        let (count, width) = range.shape
        let minute = Int(now.timeIntervalSince1970 / 60) - (count - 1 - i) * width - (width - 1)
        return Date(timeIntervalSince1970: Double(minute) * 60)
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(minutes).write(to: url, options: .atomic)
    }
    public static func load(from url: URL) -> History {
        guard let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode([Minute].self, from: data) else { return History() }
        return History(minutes: m)
    }
}
