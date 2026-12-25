import AppKit
import PulsebarCore
import ServiceManagement
import UserNotifications

@Observable final class AppModel {
    private(set) var snapshot = Snapshot()
    private(set) var history: History
    private(set) var topCPU: [ProcessUsage] = []
    private(set) var topMemory: [ProcessUsage] = []
    private(set) var topNetwork: [ProcessUsage] = []
    private(set) var topDisk: [ProcessUsage] = []
    var selected = Module.cpu { didSet { if selected != oldValue { refreshProcesses() } } }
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
    var isOpen = false { didSet { if isOpen { refreshProcesses() } else { processTask?.cancel(); processTask = nil } } }

    @ObservationIgnored var onSample: () -> Void = {}
    @ObservationIgnored var onSettingsChange: () -> Void = {}
    @ObservationIgnored private let collector = Collector()
    // Separate, so switching pages never waits for a slow `top` to finish.
    @ObservationIgnored private let processes = ProcessCollector()
    @ObservationIgnored private let activity = ProcessCollector()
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

    private func refreshProcesses() {
        processTask?.cancel()
        guard isOpen else { return }
        processTask = Task {
            while !Task.isCancelled {
                await collectProcesses(for: selected)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func collectProcesses(for module: Module) async {
        switch module {
        case .cpu, .memory:
            let all = await processes.cpuAndMemory()
            guard !Task.isCancelled, !all.isEmpty else { return }
            topCPU = Array(all.sorted { $0.cpu > $1.cpu }.prefix(6))
            topMemory = Array(all.sorted { $0.memory > $1.memory }.prefix(6))
        case .network:
            let all = await activity.network()
            if !Task.isCancelled { topNetwork = Self.busiest(all) }
        case .disk:
            let all = await activity.disk()
            if !Task.isCancelled { topDisk = Self.busiest(all) }
        default: break
        }
    }
    private static func busiest(_ all: [ProcessUsage]) -> [ProcessUsage] {
        Array(all.sorted { $0.inRate + $0.outRate > $1.inRate + $1.outRate }.prefix(6))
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
