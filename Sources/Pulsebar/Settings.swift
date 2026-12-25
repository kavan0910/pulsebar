import Foundation
import PulsebarCore

enum Module: String, CaseIterable, Codable, Identifiable {
    case cpu, gpu, memory, disk, network, sensors, battery, clock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cpu: "CPU"; case .gpu: "GPU"; case .memory: "Memory"; case .disk: "Disk"
        case .network: "Network"; case .sensors: "Sensors"; case .battery: "Battery"; case .clock: "Clock"
        }
    }
    var symbol: String {
        switch self {
        case .cpu: "cpu"; case .gpu: "square.3.layers.3d"; case .memory: "memorychip"; case .disk: "internaldrive"
        case .network: "network"; case .sensors: "thermometer.medium"; case .battery: "battery.75percent"; case .clock: "clock"
        }
    }
}

struct Settings: Codable, Equatable {
    enum Layout: String, Codable { case combined, separate }
    var shown: [Module] = [.cpu, .memory, .network, .sensors]
    var layout = Layout.combined
    var graphs = true
    var interval = 2.0
    var fahrenheit = false
    var cities: [String] = ["America/New_York", "Europe/London", "Asia/Kolkata"]
    var alerts = AlertSettings()

    private static let key = "settings"
    static func load() -> Settings {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}
