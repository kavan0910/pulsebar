import AppKit
import PulsebarCore

let arguments = CommandLine.arguments
if let i = arguments.firstIndex(of: "--dump") {
    try await Tools.dump(seconds: i + 1 < arguments.count ? Double(arguments[i + 1]) ?? 1 : 1)
} else if let i = arguments.firstIndex(of: "--render"), i + 1 < arguments.count {
    try await Tools.render(to: URL(fileURLWithPath: arguments[i + 1]))
} else {
    let testing = arguments.contains("--self-test")
    // --no-save runs the app with default settings, leaving yours and your history alone.
    let delegate = AppDelegate(model: testing || arguments.contains("--no-save") ? AppModel(settings: Settings(), history: History(), persists: false) : AppModel())
    if testing { Task { await Tools.selfTest(delegate) } }
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}
