import AppKit
import PulsebarCore
import ServiceManagement
import UserNotifications

/// What the dropdown shows. Separate from Module, which is also what the menu bar can show and what's saved.
enum Page: Hashable {
    case overview, module(Module)
    var title: String { switch self { case .overview: "Overview"; case .module(let m): m.title } }
    var symbol: String { switch self { case .overview: "waveform.path.ecg"; case .module(let m): m.symbol } }
}

/// Where the pointer is. Kept apart from the readings, so moving the mouse only redraws the cursor and its figures.
@Observable final class Pointer {
    /// Position along the graph's time axis, 0 (oldest) to 1 (now).
    var time: Double?
    /// The control or lane under the pointer.
    var over: String?
}

@Observable final class AppModel {
    private(set) var snapshot = Snapshot()
    private(set) var history: History
    private(set) var topCPU: [ProcessUsage] = []
    private(set) var topMemory: [ProcessUsage] = []
    private(set) var topNetwork: [ProcessUsage] = []
    private(set) var topDisk: [ProcessUsage] = []
    /// Pages whose process list has been measured, so "nothing is busy" can be told from "not measured yet".
    private(set) var measured: Set<Module> = []
    var page = Page.overview { didSet { if page != oldValue { pointer.time = nil; if isOpen { forgetRates() }; refreshProcesses() } } }
    @ObservationIgnored let pointer = Pointer()
    /// Months away from this one on the Clock page.
    var monthOffset = 0
    var citySearch = ""
    var range = HistoryRange.live
    var showAllSensors = false
    var loginError: String?
    var notificationsBlocked = false
    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            if persists { settings.save() }
            if settings.alerts.anyOn, !oldValue.alerts.anyOn { requestNotifications() }
            onSettingsChange()
        }
    }
    /// True while the dropdown is on screen; process lists are only collected then.
    var isOpen = false { didSet { if isOpen { refreshProcesses() } else { processTask?.cancel(); processTask = nil; forgetProcesses() } } }

    @ObservationIgnored var onSample: () -> Void = {}
    @ObservationIgnored var onSettingsChange: () -> Void = {}
    @ObservationIgnored private let collector = Collector()
    // Separate, so switching pages never waits for a slow `top` to finish.
    @ObservationIgnored private let processes = ProcessCollector()
    @ObservationIgnored private let activity = ProcessCollector()
    /// Rates need two readings; these modules have had their first.
    @ObservationIgnored private var hasBaseline: Set<Module> = []
    @ObservationIgnored private var alerts = AlertEngine()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var processTask: Task<Void, Never>?
    @ObservationIgnored private var lastSave = Date()

    static let historyURL = URL.applicationSupportDirectory.appending(path: "Pulsebar/history.json")

    /// False in the command-line modes, so they never touch your settings or history.
    @ObservationIgnored private let persists: Bool

    init(settings: Settings = .load(), history: History = .load(from: AppModel.historyURL), persists: Bool = true) {
        self.persists = persists
        self.settings = settings
        self.history = history
    }

    func start() {
        loop = Task {
            while !Task.isCancelled {
                await sampleOnce()
                try? await Task.sleep(for: .seconds(settings.interval), tolerance: .seconds(settings.interval / 10))
            }
        }
    }

    func sampleOnce() async {
        let s = await collector.sample()
        snapshot = s
        // The first reading has nothing to compare against, so it carries no CPU load or rates.
        guard s.cpu != nil else { return }
        history.add(s)
        for alert in alerts.check(s, settings.alerts, fahrenheit: settings.fahrenheit) { notify(alert) }
        if Date().timeIntervalSince(lastSave) > 600 { saveHistory() }
        onSample()
    }

    func saveHistory() {
        guard persists else { return }
        lastSave = Date()
        do { try history.save(to: Self.historyURL) } catch { NSLog("Pulsebar could not save history: \(error)") }
    }

    /// Rates compare with the last reading, so after a break they would average over the whole time away.
    private func forgetRates() {
        topNetwork = []; topDisk = []
        measured.subtract([.network, .disk]); hasBaseline = []
    }
    /// So an old list is never shown as the current one, or blamed for a problem.
    private func forgetProcesses() {
        forgetRates()
        topCPU = []; topMemory = []; measured = []
    }

    private func refreshProcesses() {
        processTask?.cancel()
        guard isOpen else { return }
        processTask = Task {
            while !Task.isCancelled {
                await collectProcesses(for: page)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// What needs attention, worst first. Load and heat are averaged over the last few readings.
    var findings: [Finding] {
        Health.findings(snapshot, limits: settings.alerts, cpu: recent(.cpu), temperature: recent(.temperature))
    }
    func finding(_ kind: Finding.Kind) -> Finding? { findings.first { $0.kind == kind } }
    func recent(_ m: Metric) -> Double? {
        let v = history.series(m, .live).suffix(5).compactMap(\.self)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
    func pages() -> [Page] { [.overview] + Module.allCases.filter { $0 != .battery || snapshot.battery != nil }.map(Page.module) }

    /// Replaces the readings with made-up ones, for the pictures of rare cases.
    func show(_ s: Snapshot, history: History, processes: [ProcessUsage]) {
        snapshot = s; self.history = history
        topCPU = processes; topMemory = processes; topNetwork = processes; topDisk = processes
        measured = processes.isEmpty ? [] : [.cpu, .memory, .network, .disk]
    }

    func collectProcesses(for page: Page) async {
        switch page {
        // The overview names the likely cause when something is wrong.
        case .overview, .module(.cpu), .module(.memory):
            let all = await processes.cpuAndMemory()
            guard !Task.isCancelled, !all.isEmpty else { return }
            topCPU = Array(all.sorted { $0.cpu > $1.cpu }.prefix(5))
            topMemory = Array(all.sorted { $0.memory > $1.memory }.prefix(5))
            measured.formUnion([.cpu, .memory])
        case .module(.network):
            let first = !hasBaseline.contains(.network)
            let all = await activity.network()
            hasBaseline.insert(.network)
            if !Task.isCancelled, !first { topNetwork = Self.busiest(all); measured.insert(.network) }
        case .module(.disk):
            let first = !hasBaseline.contains(.disk)
            let all = await activity.disk()
            hasBaseline.insert(.disk)
            if !Task.isCancelled, !first { topDisk = Self.busiest(all); measured.insert(.disk) }
        default: break
        }
    }
    private static func busiest(_ all: [ProcessUsage]) -> [ProcessUsage] {
        Array(all.sorted { $0.inRate + $0.outRate > $1.inRate + $1.outRate }.prefix(5))
    }

    // MARK: System integration

    private static var isBundled: Bool { Bundle.main.bundleIdentifier != nil }

    private(set) var opensAtLogin = false

    /// macOS owns this setting and it can be changed in System Settings, so always show what macOS says.
    func refreshLoginStatus() {
        guard Self.isBundled else { return }
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled || status == .requiresApproval
        if status == .requiresApproval { loginError = "Allow Pulsebar in System Settings, under General > Login Items." }
    }

    func setOpensAtLogin(_ on: Bool) {
        loginError = nil
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { loginError = "Couldn't change this: \(error.localizedDescription)" }
        refreshLoginStatus()
    }

    private func requestNotifications() {
        guard Self.isBundled else { return }
        Task { notificationsBlocked = !((try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false) }
    }

    private func notify(_ alert: Alert) {
        guard Self.isBundled else { return }
        let c = UNMutableNotificationContent()
        c.title = alert.title; c.body = alert.body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.id, content: c, trigger: nil))
    }
}
