import Foundation
import IOKit

/// Small helpers over the IOKit registry.
enum Registry {
    static func each(_ className: String, _ body: (io_registry_entry_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let entry = IOIteratorNext(it), entry != 0 { body(entry); IOObjectRelease(entry) }
    }
    static func property(_ e: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(e, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    static func properties(_ e: io_registry_entry_t) -> [String: Any] {
        var p: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(e, &p, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return [:] }
        return p?.takeRetainedValue() as? [String: Any] ?? [:]
    }
}

enum Sysctl {
    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self)
    }
    static func value<T: BitwiseCopyable>(_ name: String, _ initial: T) -> T? {
        var v = initial, size = MemoryLayout<T>.size
        return sysctlbyname(name, &v, &size, nil, 0) == 0 ? v : nil
    }
}
