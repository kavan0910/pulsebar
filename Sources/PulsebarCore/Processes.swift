import Darwin
import Foundation

/// Per-process figures. Only asked for while a dropdown is open, because it costs far more than the rest.
public actor ProcessCollector {
    private var lastNetwork: [Int32: (UInt64, UInt64)] = [:], networkTime: ContinuousClock.Instant?
    private var lastDisk: [Int32: (UInt64, UInt64)] = [:], diskTime: ContinuousClock.Instant?
    private let clock = ContinuousClock()
    public init() {}

    /// `top` may read every process, including ones owned by the system; we may not. Takes about a second.
    public func cpuAndMemory() -> [ProcessUsage] {
        Self.parseTop(Self.run("/usr/bin/top", ["-l", "2", "-s", "1", "-stats", "pid,cpu,mem,command"])).map { p in
            var p = p; p.name = Self.fullName(p.id) ?? p.name; return p
        }
    }

    public static func parseTop(_ text: String) -> [ProcessUsage] {
        // The first of the two reports has no CPU figures yet, so use what follows the last header.
        guard let header = text.range(of: "PID ", options: .backwards) else { return [] }
        return text[header.lowerBound...].split(separator: "\n").dropFirst().compactMap { line in
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = Int32(f[0]), let cpu = Double(f[1]) else { return nil }
            return ProcessUsage(id: pid, name: f[3].trimmingCharacters(in: .whitespaces), cpu: cpu, memory: bytes(f[2]))
        }
    }

    /// Reads top's sizes, such as "1234M+" or "12G".
    static func bytes(_ s: Substring) -> UInt64 {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
        let scale: Double = switch t.last { case "K": 1024; case "M": 1_048_576; case "G": 1_073_741_824; default: 1 }
        return UInt64((Double(t.trimmingCharacters(in: .letters)) ?? 0) * scale)
    }

    public func network() -> [ProcessUsage] {
        let text = Self.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"])
        var now: [Int32: (UInt64, UInt64)] = [:], names: [Int32: String] = [:]
        for (pid, name, down, up) in Self.parseNettop(text) { now[pid] = (down, up); names[pid] = name }
        defer { lastNetwork = now; networkTime = clock.now }
        return rates(now, lastNetwork, since: networkTime) { Self.fullName($0) ?? names[$0] ?? "?" }
    }

    /// Lines look like "Google Chrome H.1234,5678,910,".
    public static func parseNettop(_ text: String) -> [(Int32, String, UInt64, UInt64)] {
        text.split(separator: "\n").compactMap { line in
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 3, let dot = f[0].lastIndex(of: "."), let pid = Int32(f[0][f[0].index(after: dot)...]),
                  let down = UInt64(f[1]), let up = UInt64(f[2]) else { return nil }
            return (pid, String(f[0][..<dot]), down, up)
        }
    }

    /// Covers your own processes only; macOS hides disk activity of the system's.
    public func disk() -> [ProcessUsage] {
        var pids = [Int32](repeating: 0, count: 8192)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        var now: [Int32: (UInt64, UInt64)] = [:]
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            if r == 0 { now[pid] = (info.ri_diskio_bytesread, info.ri_diskio_byteswritten) }
        }
        defer { lastDisk = now; diskTime = clock.now }
        return rates(now, lastDisk, since: diskTime) { Self.fullName($0) ?? "Process \($0)" }
    }

    private func rates(_ now: [Int32: (UInt64, UInt64)], _ old: [Int32: (UInt64, UInt64)], since: ContinuousClock.Instant?, name: (Int32) -> String) -> [ProcessUsage] {
        guard let since else { return [] }
        let c = (clock.now - since).components, seconds = max(Double(c.seconds) + Double(c.attoseconds) / 1e18, 0.1)
        return now.compactMap { pid, v in
            guard let o = old[pid], v.0 >= o.0, v.1 >= o.1, v.0 + v.1 > o.0 + o.1 else { return nil }
            return ProcessUsage(id: pid, name: name(pid), inRate: Double(v.0 - o.0) / seconds, outRate: Double(v.1 - o.1) / seconds)
        }
    }

    private static func fullName(_ pid: Int32) -> String? {
        var buf = [UInt8](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else {
            // Happens when an app was updated while running, so its original file is gone.
            guard proc_name(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
            return String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self)
        }
        return String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self).split(separator: "/").last.map(String.init)
    }

    private static func run(_ path: String, _ arguments: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
