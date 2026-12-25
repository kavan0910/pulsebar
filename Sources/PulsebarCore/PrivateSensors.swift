import Foundation

// Undocumented but long-stable system calls; there is no public API for temperature or GPU energy.
@_silgen_name("IOHIDEventSystemClientCreate") private func HIDCreate(_ a: CFAllocator?) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventSystemClientSetMatching") private func HIDSetMatching(_ c: AnyObject, _ m: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices") private func HIDCopyServices(_ c: AnyObject) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty") private func HIDCopyProperty(_ s: AnyObject, _ k: CFString) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDServiceClientCopyEvent") private func HIDCopyEvent(_ s: AnyObject, _ t: Int64, _ o: Int32, _ ts: Int64) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventGetFloatValue") private func HIDFloat(_ e: AnyObject, _ f: Int32) -> Double

final class TemperatureSensors {
    private let client: AnyObject
    private let services: [(name: String, service: AnyObject)]

    init?() {
        guard let c = HIDCreate(nil)?.takeRetainedValue() else { return nil }
        _ = HIDSetMatching(c, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        client = c
        let found = (HIDCopyServices(c)?.takeRetainedValue() as? [AnyObject]) ?? []
        services = found.map { ((HIDCopyProperty($0, "Product" as CFString)?.takeRetainedValue() as? String) ?? "Sensor", $0) }
    }

    func read() -> [SensorReading.Temperature] {
        services.compactMap { name, service in
            guard let e = HIDCopyEvent(service, 15, 0, 0)?.takeRetainedValue() else { return nil }
            return .init(name: name, celsius: HIDFloat(e, 15 << 16))
        }
    }
}

extension SensorReading {
    /// Drops impossible values, merges sensors that share a name, and derives the headline figures.
    public init(raw: [Temperature]) {
        var byName: [String: Double] = [:]
        for t in raw where t.celsius > 0 && t.celsius < 130 { byName[t.name] = max(byName[t.name] ?? 0, t.celsius) }
        all = byName.map { .init(name: $0, celsius: $1) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let die = all.filter { $0.name.contains("tdie") }.map(\.celsius)
        chipAverage = die.isEmpty ? nil : die.reduce(0, +) / Double(die.count)
        chipHottest = die.max()
        battery = all.first { $0.name.contains("battery") }?.celsius
        storage = all.filter { $0.name.hasPrefix("NAND") }.map(\.celsius).max()
    }
}

@_silgen_name("IOReportCopyChannelsInGroup") private func IORCopyGroup(_ g: CFString?, _ s: CFString?, _ a: UInt64, _ b: UInt64, _ c: UInt64) -> Unmanaged<CFMutableDictionary>?
@_silgen_name("IOReportCreateSubscription") private func IORSubscribe(_ a: UnsafeRawPointer?, _ ch: CFMutableDictionary, _ out: UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, _ id: UInt64, _ o: CFTypeRef?) -> Unmanaged<AnyObject>?
@_silgen_name("IOReportCreateSamples") private func IORSamples(_ s: AnyObject, _ ch: CFMutableDictionary, _ o: CFTypeRef?) -> Unmanaged<CFDictionary>?
@_silgen_name("IOReportChannelGetChannelName") private func IORName(_ c: CFDictionary) -> Unmanaged<CFString>?
@_silgen_name("IOReportChannelGetUnitLabel") private func IORUnit(_ c: CFDictionary) -> Unmanaged<CFString>?
@_silgen_name("IOReportSimpleGetIntegerValue") private func IORInteger(_ c: CFDictionary, _ e: UnsafeMutablePointer<Int32>?) -> Int64

/// Total GPU energy so far. The CPU channels read zero without admin rights, so they aren't used.
final class GPUEnergy {
    private let subscription: AnyObject
    private let channels: CFMutableDictionary

    init?() {
        guard let all = IORCopyGroup("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else { return nil }
        // Subscribe to the one channel we read; the full group has well over a hundred.
        let dict = all as NSMutableDictionary
        if let list = dict["IOReportChannels"] as? [CFDictionary] {
            dict["IOReportChannels"] = list.filter { IORName($0)?.takeUnretainedValue() as String? == "GPU Energy" }
        }
        var out: Unmanaged<CFMutableDictionary>?
        guard let s = IORSubscribe(nil, dict, &out, 0, nil)?.takeRetainedValue(), let ch = out?.takeRetainedValue() else { return nil }
        subscription = s; channels = ch
    }

    func joules() -> Double? {
        guard let sample = IORSamples(subscription, channels, nil)?.takeRetainedValue() as NSDictionary?,
              let list = sample["IOReportChannels"] as? [CFDictionary] else { return nil }
        for c in list where IORName(c)?.takeUnretainedValue() as String? == "GPU Energy" {
            let scale: Double? = switch (IORUnit(c)?.takeUnretainedValue() as String?)?.trimmingCharacters(in: .whitespaces) {
            case "nJ": 1e-9
            case "uJ": 1e-6
            case "mJ": 1e-3
            default: nil
            }
            return scale.map { Double(IORInteger(c, nil)) * $0 }
        }
        return nil
    }
}
