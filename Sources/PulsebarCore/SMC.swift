import Foundation
import IOKit

/// Read-only access to the System Management Controller. The 80-byte request is addressed by offset:
/// key 0, size 28, type 32, result 40, command 42, value 48.
final class SMC {
    private var connection: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
    }
    deinit { IOServiceClose(connection) }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: 80), size = 80
        return IOConnectCallStructMethod(connection, 2, input, 80, &out, &size) == KERN_SUCCESS && out[40] == 0 ? out : nil
    }

    func read(_ key: String) -> Double? {
        var request = [UInt8](repeating: 0, count: 80)
        request.replaceSubrange(0..<4, with: key.utf8.reversed())
        request[42] = 9
        guard let info = call(request) else { return nil }
        request.replaceSubrange(28..<32, with: info[28..<32])
        request[42] = 5
        guard let out = call(request) else { return nil }
        switch String(decoding: info[32..<36].reversed(), as: UTF8.self) {
        case "flt ": return Double(Float(bitPattern: (0..<4).reduce(0) { $0 | UInt32(out[48 + $1]) << (8 * UInt32($1)) }))
        case "ui8 ": return Double(out[48])
        case "fpe2": return Double(Int(out[48]) << 8 | Int(out[49])) / 4
        default: return nil
        }
    }

    func fans() -> [SensorReading.Fan] {
        guard let n = read("FNum"), n > 0, n < 10 else { return [] }
        return (0..<Int(n)).compactMap { i in read("F\(i)Ac").map { .init(id: i, rpm: $0, max: read("F\(i)Mx")) } }
    }
}
