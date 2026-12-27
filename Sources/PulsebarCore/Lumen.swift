import Foundation

/// The monitor controls offered from Lumen, the local server that drives the external monitor.
public enum LumenControl: String, CaseIterable, Sendable {
    case brightness, volume
}

public enum LumenFailure: Error, Equatable, Sendable {
    /// Nothing answered.
    case notRunning
    /// The server answered, but not with the monitor's readings.
    case noMonitor

    public var message: String {
        switch self { case .notRunning: "Lumen isn't running."; case .noMonitor: "Lumen can't reach the monitor." }
    }
}

public struct LumenClient: Sendable {
    public let base: URL
    private let session: URLSession

    public init(base: URL) {
        self.base = base
        let c = URLSessionConfiguration.ephemeral
        // A read talks to the monitor over a slow wire, and queues behind other reads and writes.
        c.timeoutIntervalForRequest = 20
        session = URLSession(configuration: c)
    }

    /// The controls the monitor reports, out of a reply to /api/state. It leaves out the ones it doesn't have.
    public static func values(from data: Data) throws -> [LumenControl: Int] {
        struct State: Decodable { struct Control: Decodable { let value: Int }; let controls: [String: Control] }
        let controls = try JSONDecoder().decode(State.self, from: data).controls
        return Dictionary(uniqueKeysWithValues: LumenControl.allCases.compactMap { c in controls[c.rawValue].map { (c, min(max($0.value, 0), 100)) } })
    }

    public func read() async throws(LumenFailure) -> [LumenControl: Int] {
        let data = try await send(URLRequest(url: base.appending(path: "api/state")))
        do { return try Self.values(from: data) } catch { throw .noMonitor }
    }

    public func write(_ control: LumenControl, _ value: Int) async throws(LumenFailure) {
        var request = URLRequest(url: base.appending(path: "api/set"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = Data(#"{"name":"\#(control.rawValue)","value":\#(value)}"#.utf8)
        _ = try await send(request)
    }

    private func send(_ request: URLRequest) async throws(LumenFailure) -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch {
            // Logged, so a blocked or timed-out request can be told from a server that's off.
            NSLog("Pulsebar could not reach Lumen: \(error.localizedDescription)")
            throw .notRunning
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw .noMonitor }
        return data
    }
}

/// Writes waiting for the monitor: one at a time, and only the latest value of each control.
public struct LumenWrites: Sendable {
    private var waiting: [LumenControl: Int] = [:]
    private var inFlight = false
    public init() {}
    public var isIdle: Bool { !inFlight && waiting.isEmpty }

    public mutating func set(_ control: LumenControl, _ value: Int) { waiting[control] = value }
    /// The write to send now, or nil while one is on its way or nothing is waiting.
    public mutating func next() -> (control: LumenControl, value: Int)? {
        guard !inFlight, let control = LumenControl.allCases.first(where: { waiting[$0] != nil }), let value = waiting.removeValue(forKey: control) else { return nil }
        inFlight = true
        return (control, value)
    }
    public mutating func finish() { inFlight = false }
    public mutating func clear() { waiting = [:] }
}
