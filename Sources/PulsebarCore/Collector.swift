import CoreWLAN
import Foundation
import IOKit
import SystemConfiguration

/// Reads every sensor off the main thread. System handles are opened once and reused.
public actor Collector {
    private let smc = SMC()
    private let temperatures = TemperatureSensors()
    private let gpuEnergy = GPUEnergy()
    private let clusters = Collector.coreClusters()
    private let gpuInfo = Collector.gpuInfo()
    private let clock = ContinuousClock()
    private var lastTime: ContinuousClock.Instant?
    private var lastTicks: [CoreTicks] = []
    private var lastJoules: Double?
    private var diskRead = RateCounter(), diskWrite = RateCounter()
    private var interfaces: [String: (down: RateCounter, up: RateCounter)] = [:]
    private var sessionDown: UInt64 = 0, sessionUp: UInt64 = 0
    private var volumes: [Volume] = [], volumesRead: ContinuousClock.Instant?

    public init() {}

    public func sample() -> Snapshot {
        let now = clock.now
        let elapsed = lastTime.map { d in let c = (now - d).components; return Double(c.seconds) + Double(c.attoseconds) / 1e18 }
        lastTime = now
        let seconds = max(elapsed ?? 1, 0.001)
        var s = Snapshot()
        s.cpu = cpu()
        s.gpu = gpu(seconds)
        s.memory = Self.memory()
        s.disk = disk(seconds, now)
        s.network = network(seconds)
        s.battery = Self.battery()
        s.sensors = SensorReading(raw: temperatures?.read() ?? [])
        s.sensors.fans = smc?.fans() ?? []
        s.systemWatts = smc?.read("PSTR")
        s.adapterWatts = s.battery?.pluggedIn == false ? nil : smc?.read("PDTR")
        return s
    }

    // MARK: CPU

    private static func coreClusters() -> [Int: String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }
        var it: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &it) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(it) }
        let names = ["P": Sysctl.string("hw.perflevel0.name") ?? "Performance", "E": Sysctl.string("hw.perflevel1.name") ?? "Efficiency"]
        var out: [Int: String] = [:]
        while case let e = IOIteratorNext(it), e != 0 {
            defer { IOObjectRelease(e) }
            guard let id = (Registry.property(e, "logical-cpu-id") as? NSNumber)?.intValue,
                  let type = Registry.property(e, "cluster-type") as? Data else { continue }
            let letter = String(decoding: type.prefix { $0 != 0 }, as: UTF8.self)
            out[id] = names[letter] ?? letter
        }
        return out
    }

    private func cpu() -> CPUReading? {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        let ticks = (0..<Int(count)).map { c in
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[c * Int(CPU_STATE_MAX) + Int(state)]) }
            return CoreTicks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM), idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
        let old = lastTicks
        lastTicks = ticks
        guard old.count == ticks.count else { return nil }
        let deltas = zip(ticks, old).map { $0.since($1) }
        let total = max(deltas.reduce(0) { $0 + $1.total }, 1)
        var load = [0.0, 0, 0], boot = timeval(), bootSize = MemoryLayout<timeval>.size
        getloadavg(&load, 3)
        sysctlbyname("kern.boottime", &boot, &bootSize, nil, 0)
        return CPUReading(
            user: deltas.reduce(0) { $0 + $1.user } / total,
            system: deltas.reduce(0) { $0 + $1.system } / total,
            cores: deltas.enumerated().map { .init(id: $0, cluster: clusters[$0] ?? "Cores", load: $1.total == 0 ? 0 : ($1.user + $1.system) / $1.total) },
            loadAverage: load,
            uptime: Date().timeIntervalSince1970 - Double(boot.tv_sec))
    }

    // MARK: GPU

    private static func gpuInfo() -> (name: String, cores: Int?) {
        var out: (String, Int?) = ("GPU", nil)
        Registry.each("IOAccelerator") { e in
            if let n = Registry.property(e, "model") as? String { out.0 = n }
            if let c = Registry.property(e, "gpu-core-count") as? NSNumber { out.1 = c.intValue }
        }
        return out
    }

    private func gpu(_ seconds: Double) -> GPUReading? {
        var reading: GPUReading?
        Registry.each("IOAccelerator") { e in
            guard let p = Registry.property(e, "PerformanceStatistics") as? [String: Any] else { return }
            func fraction(_ key: String) -> Double? { (p[key] as? NSNumber).map { $0.doubleValue / 100 } }
            guard let device = fraction("Device Utilization %") else { return }
            reading = GPUReading(name: gpuInfo.name, coreCount: gpuInfo.cores, device: device, renderer: fraction("Renderer Utilization %"),
                                 tiler: fraction("Tiler Utilization %"), memoryBytes: (p["In use system memory"] as? NSNumber)?.uint64Value)
        }
        let joules = gpuEnergy?.joules()
        if let joules, let last = lastJoules, joules >= last { reading?.watts = (joules - last) / seconds }
        lastJoules = joules
        return reading
    }

    // MARK: Memory

    private static func memory() -> MemoryReading? {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let r = withUnsafeMutablePointer(to: &v) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let page = UInt64(getpagesize())
        let internalPages = UInt64(v.internal_page_count), purgeable = UInt64(v.purgeable_count)
        let swap = Sysctl.value("vm.swapusage", xsw_usage())
        let level = Sysctl.value("kern.memorystatus_vm_pressure_level", Int32(1)) ?? 1
        // Same breakdown as Activity Monitor: app + wired + compressed is "used".
        return MemoryReading(
            total: ProcessInfo.processInfo.physicalMemory,
            app: (internalPages > purgeable ? internalPages - purgeable : 0) * page,
            wired: UInt64(v.wire_count) * page, compressed: UInt64(v.compressor_page_count) * page,
            cached: (UInt64(v.external_page_count) + purgeable) * page,
            swapUsed: swap?.xsu_used ?? 0, swapTotal: swap?.xsu_total ?? 0,
            pressure: .init(rawValue: Int(level)) ?? .normal)
    }

    // MARK: Disk

    private func disk(_ seconds: Double, _ now: ContinuousClock.Instant) -> DiskReading {
        // Free space changes slowly and is slow to ask for.
        if volumesRead.map({ now - $0 > .seconds(30) }) ?? true { volumes = Self.readVolumes(); volumesRead = now }
        var read: UInt64 = 0, write: UInt64 = 0
        Registry.each("IOBlockStorageDriver") { e in
            // A mounted disk image also writes through the real disk; don't count it twice.
            let link = IORegistryEntrySearchCFProperty(e, kIOServicePlane, "Protocol Characteristics" as CFString, kCFAllocatorDefault,
                                                       IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
            if link?["Physical Interconnect"] as? String == "Virtual Interface" { return }
            guard let s = Registry.property(e, "Statistics") as? [String: Any] else { return }
            read += (s["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (s["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return DiskReading(volumes: volumes, readRate: Double(diskRead.advance(to: read)) / seconds, writeRate: Double(diskWrite.advance(to: write)) / seconds)
    }

    private static func readVolumes() -> [Volume] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: keys), let total = v.volumeTotalCapacity, total > 0 else { return nil }
            // Matches Finder, which counts purgeable space as free. Other file systems report 0 for it.
            let important = v.volumeAvailableCapacityForImportantUsage ?? 0
            return Volume(name: v.volumeName ?? url.lastPathComponent, path: url.path, total: Int64(total),
                          available: important > 0 ? important : Int64(v.volumeAvailableCapacity ?? 0))
        }
    }

    // MARK: Network

    private func network(_ seconds: Double) -> NetworkReading {
        var down: UInt64 = 0, up: UInt64 = 0
        // Only physical links: VPN traffic also passes through these, so adding tunnels would double it.
        for (name, bytes) in Self.interfaceBytes() where name.hasPrefix("en") {
            var c = interfaces[name] ?? (RateCounter(wrapsAt4GB: true), RateCounter(wrapsAt4GB: true))
            down += c.down.advance(to: bytes.0); up += c.up.advance(to: bytes.1)
            interfaces[name] = c
        }
        sessionDown += down; sessionUp += up
        var n = NetworkReading(downRate: Double(down) / seconds, upRate: Double(up) / seconds)
        n.sessionDown = sessionDown; n.sessionUp = sessionUp
        let primary = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        n.interface = primary?["PrimaryInterface"] as? String
        let addresses = Self.ipv4Addresses()
        n.address = n.interface.flatMap { addresses[$0] }
        n.vpnActive = addresses.keys.contains { $0.hasPrefix("utun") || $0.hasPrefix("ipsec") || $0.hasPrefix("ppp") }
        if let wifi = CWWiFiClient.shared().interface(), wifi.interfaceName == n.interface, wifi.rssiValue() != 0 {
            n.wifiSignal = wifi.rssiValue(); n.wifiLinkRate = wifi.transmitRate()
        }
        return n
    }

    static func interfaceBytes() -> [String: (UInt64, UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        size += 4096
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return [:] }
        var out: [String: (UInt64, UInt64)] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= size {
                let length = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length > 0 else { break }
                if raw[offset + 3] == UInt8(RTM_IFINFO2), offset + MemoryLayout<if_msghdr2>.size <= size {
                    let m = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil {
                        out[String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)] = (m.ifm_data.ifi_ibytes, m.ifm_data.ifi_obytes)
                    }
                }
                offset += length
            }
        }
        return out
    }

    private static func ipv4Addresses() -> [String: String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [:] }
        defer { freeifaddrs(head) }
        var out: [String: String] = [:], next = head
        while let a = next {
            next = a.pointee.ifa_next
            guard let sa = a.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            out[String(cString: a.pointee.ifa_name)] = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }
        return out
    }

    // MARK: Battery

    private static func battery() -> BatteryReading? {
        var reading: BatteryReading?
        Registry.each("AppleSmartBattery") { e in reading = BatteryReading(registry: Registry.properties(e)) }
        Registry.each("AppleDeviceManagementHIDEventService") { e in
            guard let p = (Registry.property(e, "BatteryPercent") as? NSNumber)?.intValue else { return }
            reading?.accessories.append(.init(name: Registry.property(e, "Product") as? String ?? "Accessory", percent: p))
        }
        return reading
    }
}

extension BatteryReading {
    public init?(registry p: [String: Any]) {
        let nested = p["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? { ((p[key] ?? nested[key]) as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) } }
        guard let current = int("CurrentCapacity"), let maximum = int("MaxCapacity"), maximum > 0 else { return nil }
        percent = min(100, Int((Double(current) / Double(maximum) * 100).rounded()))
        charging = p["IsCharging"] as? Bool ?? false
        pluggedIn = p["ExternalConnected"] as? Bool ?? false
        // 65535 is the battery's way of saying "still working it out".
        let time = int("TimeRemaining")
        minutesLeft = (charging || !pluggedIn) && time != 65535 && time != 0 ? time : nil
        cycles = int("CycleCount")
        if let design = int("DesignCapacity"), design > 0, let full = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity") {
            healthPercent = min(100, Int((Double(full) / Double(design) * 100).rounded()))
        }
        if let mA = int("Amperage"), let mV = int("Voltage") { watts = Double(mA) * Double(mV) / 1e6 }
        adapterRating = pluggedIn ? ((p["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber)?.intValue : nil
    }
}
