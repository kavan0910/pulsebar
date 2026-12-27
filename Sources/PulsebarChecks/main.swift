import Foundation
import PulsebarCore

// Run with: swift run PulsebarChecks
var passed = 0, failed = 0
func expect<T: Equatable>(_ what: String, _ got: T, _ want: T) {
    if got == want { passed += 1; print("PASS  \(what)") } else { failed += 1; print("FAIL  \(what): got \(got), wanted \(want)") }
}

// Formatting
expect("memory uses 1024", Format.memory(17_179_869_184), "16.0 GB")
expect("storage uses 1000", Format.storage(494_332_366_848), "494 GB")
expect("storage rounds up to the next unit", Format.storage(999_999), "1.0 MB")
expect("negative rate shows as zero", Format.rate(-5), "0 B/s")
expect("idle short rate", Format.shortRate(0), "0K")
expect("short rate", Format.shortRate(12_340_000), "12.3M")
expect("short rate stays within five characters", [0.0, 999, 99_949, 99_951, 999_499, 999_501, 5e7, 9.996e8, 5e9].map { Format.shortRate($0).count <= 5 }.contains(false), false)
expect("percent is capped", Format.percent(1.7), "100%")
expect("fahrenheit", Format.temperature(100, fahrenheit: true), "212°")
expect("duration", [Format.duration(minutes: 5), Format.duration(minutes: 125), Format.duration(minutes: 4458)], ["5m", "2h 5m", "3d 2h"])

// Counters
var plain = RateCounter()
expect("first reading adds nothing", plain.advance(to: 5000), 0)
expect("growth", plain.advance(to: 7000), 2000)
expect("reset adds nothing", plain.advance(to: 10), 0)
var wrapping = RateCounter(wrapsAt4GB: true)
_ = wrapping.advance(to: (1 << 32) - 1024)
expect("4 GB wrap keeps counting", wrapping.advance(to: 2048), 3072)
_ = wrapping.advance(to: 500_000_000)
expect("interface reset is not a 3 GB spike", wrapping.advance(to: 0), 0)
let wrapped = CoreTicks(user: 5, system: 10, idle: 85, nice: 0).since(CoreTicks(user: UInt32.max - 4, system: 0, idle: 0, nice: 0))
expect("CPU ticks wrap", [wrapped.user, wrapped.system, wrapped.total], [10, 10, 105])

// Sensors
let sensors = SensorReading(raw: [.init(name: "PMU tdev1", celsius: -21.9), .init(name: "PMU tdie1", celsius: 60), .init(name: "PMU tdie2", celsius: 70),
                                  .init(name: "gas gauge battery", celsius: 34), .init(name: "gas gauge battery", celsius: 35), .init(name: "NAND CH0 temp", celsius: 55)])
expect("impossible and duplicate sensors dropped", sensors.all.count, 4)
expect("chip average and hottest", [sensors.chipAverage, sensors.chipHottest], [65, 70])
expect("battery and storage", [sensors.battery, sensors.storage], [35, 55])
expect("no sensors means no figure", SensorReading(raw: []).chipAverage, nil)

// Battery
func battery(_ extra: [String: Any]) -> BatteryReading? {
    BatteryReading(registry: ["CurrentCapacity": 80, "MaxCapacity": 100, "Voltage": 12000, "BatteryData": ["DesignCapacity": 4629, "NominalChargeCapacity": 4212]].merging(extra) { $1 })
}
let discharging = battery(["Amperage": NSNumber(value: UInt64(bitPattern: -1500)), "TimeRemaining": 300, "ExternalConnected": false])
expect("discharge is negative watts", discharging?.watts, -18)
expect("time left", discharging?.minutesLeft, 300)
expect("health from nested data", discharging?.healthPercent, 91)
expect("65535 means unknown", battery(["TimeRemaining": 65535])?.minutesLeft, nil)
expect("a Mac without a battery", BatteryReading(registry: [:]) == nil, true)

// Process parsing
let top = "PID %CPU MEM COMMAND\n1 0.0 10M launchd\nProcesses: 2\nPID   %CPU MEM    COMMAND\n393   21.5 1234M+ WindowServer\n77    3.0  12G-   Google Chrome He\n"
let parsed = ProcessCollector.parseTop(top)
expect("top uses its second report", parsed.map(\.id), [393, 77])
expect("top names keep spaces", parsed.last?.name, "Google Chrome He")
expect("top sizes", parsed.map(\.memory), [1_293_942_784, 12_884_901_888])
let net = ProcessCollector.parseNettop(",bytes_in,bytes_out,\nGoogle Chrome H.1234,5678,910,\ncom.apple.x.42,1,2,\n")
expect("nettop pids", net.map(\.0), [1234, 42])
expect("nettop names keep spaces and dots", net.map(\.1), ["Google Chrome H", "com.apple.x"])

// History
let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func values(_ cpu: Double) -> [Double?] { Metric.allCases.map { $0 == .cpu ? cpu : nil } }
var h = History()
for s in 0..<180 { h.add(values(s < 60 ? 0.2 : 0.4), at: t0.addingTimeInterval(Double(s))) }
expect("live series is fixed length", h.series(.cpu, .live).count, 120)
expect("minutes are averaged, including the current one", h.series(.cpu, .hour, now: t0.addingTimeInterval(179)).suffix(3), [0.2, 0.4, 0.4])
expect("missing metric stays empty", h.series(.gpu, .hour, now: t0).allSatisfy { $0 == nil }, true)
expect("asleep shows as a gap", h.series(.cpu, .hour, now: t0.addingTimeInterval(600)).suffix(8), [nil, nil, nil, nil, nil, nil, nil, nil])
expect("day and week lengths", [h.series(.cpu, .day).count, h.series(.cpu, .week).count], [144, 168])
var long = History()
for m in 0..<11_000 { long.add(values(0.5), at: t0.addingTimeInterval(Double(m) * 60)) }
expect("history stops at 7 days", long.minutes.count, 10_080)
let file = FileManager.default.temporaryDirectory.appending(path: "pulsebar-\(UUID()).json")
try h.save(to: file)
expect("history survives a restart", History.load(from: file).series(.cpu, .hour, now: t0.addingTimeInterval(179)).suffix(3), [0.2, 0.4, nil])
try Data("broken".utf8).write(to: file)
expect("damaged history starts fresh", History.load(from: file).minutes.count, 0)
try FileManager.default.removeItem(at: file)
h.add(values(0.9), at: t0.addingTimeInterval(-3600)); h.add(values(0.9), at: t0.addingTimeInterval(-3500))
expect("clock set backwards keeps order", h.minutes.count, 1)

// Alerts
var engine = AlertEngine(), on = AlertSettings()
func hot(_ c: Double, _ at: Double) -> Snapshot { var s = Snapshot(); s.date = t0.addingTimeInterval(at); s.sensors.chipAverage = c; return s }
expect("off by default", engine.check(hot(120, 0), on).count, 0)
on.temperatureOn = true
expect("waits for it to last", engine.check(hot(99, 1), on).count, 0)
expect("fires", engine.check(hot(99, 12), on).map(\.id), ["temperature"])
expect("fires once", engine.check(hot(99, 60), on).count, 0)
_ = engine.check(hot(93, 61), on)
expect("hovering near the limit doesn't refire", engine.check(hot(96, 62), on).count + engine.check(hot(96, 80), on).count, 0)
_ = engine.check(hot(70, 90), on); _ = engine.check(hot(99, 91), on)
expect("fires again after recovering", engine.check(hot(99, 102), on).count, 1)

// Live timing
var napped = History()
for i in 0..<5 { napped.add(values(0.5), at: t0.addingTimeInterval(Double(i) * 2)) }
expect("live readings keep their times", [napped.liveDates.first, napped.liveDates.last], [t0, t0.addingTimeInterval(8)])
napped.add(values(0.5), at: t0.addingTimeInterval(4000))
expect("live starts again after sleep", [napped.liveDates.count, napped.series(.cpu, .live).compactMap(\.self).count], [1, 1])
expect("the last hour bucket is this minute", History.bucketDate(59, .hour, now: t0.addingTimeInterval(30)), t0)
expect("a day starts 24 hours back", History.bucketDate(0, .day, now: t0).timeIntervalSince(t0) / 60, -1439)
expect("time ago", [0.2, 40, 61, 238, 7300].map { Format.ago($0) }, ["Now", "40 s ago", "1 min ago", "4 min ago", "2 h ago"])
expect("graph scales are round numbers", [Format.niceCeiling(0, atLeast: 1e5), Format.niceCeiling(1.2e6, atLeast: 1e5), Format.niceCeiling(5e6, atLeast: 1e5), Format.niceCeiling(6e6, atLeast: 1e5)], [1e5, 2e6, 5e6, 1e7])

// Health
func findings(_ change: (inout Snapshot) -> Void, cpu: Double? = 0.2, temperature: Double? = 50) -> [Finding] {
    var s = Snapshot(); s.disk.volumes = [Volume(name: "Macintosh HD", path: "/", total: 500_000_000_000, available: 200_000_000_000)]
    s.battery = battery(["ExternalConnected": false]); change(&s)
    return Health.findings(s, limits: AlertSettings(), cpu: cpu, temperature: temperature)
}
expect("a healthy Mac has no findings", findings { _ in }.count, 0)
expect("no readings means no findings", Health.findings(Snapshot(), limits: AlertSettings(), cpu: nil, temperature: nil).count, 0)
expect("a busy CPU is not a fault", findings({ _ in }, cpu: 0.95).map(\.level), [.busy])
expect("hot chip", findings({ _ in }, temperature: 96).map(\.level), [.notice])
expect("the worst comes first", findings({ $0.disk.volumes[0].available = 2_000_000_000 }, cpu: 1, temperature: 96).map(\.kind), [.disk, .temperature, .cpu])
expect("a low battery that is charging is fine", findings { $0.battery?.percent = 5; $0.battery?.pluggedIn = true }.count, 0)
expect("a low battery", findings { $0.battery?.percent = 12 }.map(\.level), [.notice])
expect("only the startup disk counts", findings { $0.disk.volumes.append(Volume(name: "USB", path: "/Volumes/USB", total: 1000, available: 0)) }.count, 0)

// Lumen
func lumen(_ json: String) -> [LumenControl: Int]? { try? LumenClient.values(from: Data(json.utf8)) }
expect("Lumen state", lumen(#"{"controls":{"brightness":{"value":30,"max":100,"locked":false},"volume":{"value":55,"max":100,"locked":false},"contrast":{"value":70,"max":100,"locked":true}},"modes":[],"current":"x","trial":null}"#), [.brightness: 30, .volume: 55])
expect("Lumen state without volume", lumen(#"{"controls":{"brightness":{"value":30,"max":100,"locked":false}},"modes":[]}"#), [.brightness: 30])
expect("a reply that isn't a state", lumen(#"{"error":"no external monitor"}"#), nil)
var writes = LumenWrites()
func sent() -> [String] { writes.next().map { ["\($0.control.rawValue) \($0.value)"] } ?? [] }
writes.set(.brightness, 31)
expect("the first value goes at once", sent(), ["brightness 31"])
writes.set(.brightness, 32); writes.set(.brightness, 33); writes.set(.volume, 5)
expect("one write at a time", sent(), [])
writes.finish()
expect("then only the latest value", sent(), ["brightness 33"])
writes.finish()
expect("the other control follows", sent(), ["volume 5"])
expect("busy until the last one lands", writes.isIdle, false)
writes.finish()
expect("then idle", writes.isIdle, true)
writes.set(.volume, 9); writes.clear()
expect("a failure drops what's waiting", sent(), [])

print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
