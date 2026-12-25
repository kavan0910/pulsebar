import AppKit
import PulsebarCore
import SwiftUI

/// Command-line modes for checking the app without opening it.
enum Tools {
    /// Prints one reading, measured over the given time, as JSON.
    static func dump(seconds: Double) async throws {
        let c = Collector()
        _ = await c.sample()
        try await Task.sleep(for: .seconds(seconds))
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        print(String(decoding: try e.encode(await c.sample()), as: UTF8.self))
    }

    /// Saves pictures of every dropdown, Settings and the menu bar readout, using live data.
    static func render(to folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let model = AppModel(settings: Settings(), history: History(), persists: false)
        for _ in 0..<12 { await model.sampleOnce(); try await Task.sleep(for: .milliseconds(400)) }
        for m in [Module.cpu, .network, .disk] { await model.collectProcesses(for: m) }
        try await Task.sleep(for: .seconds(1))
        for m in [Module.network, .disk] { await model.collectProcesses(for: m) }
        for dark in [true, false] {
            let suffix = dark ? "dark" : "light"
            for m in Module.allCases {
                model.selected = m
                try save(Dropdown(model: model), dark, folder.appending(path: "\(m.rawValue)-\(suffix).png"))
            }
            try save(SettingsView(model: model), dark, folder.appending(path: "settings-\(suffix).png"))
            let bar = MenuBarImage.make(Module.allCases, model)
            try save(Image(nsImage: bar).renderingMode(.template).foregroundStyle(.primary).padding(4), dark, folder.appending(path: "menubar-\(suffix).png"))
        }
    }

    /// Drives the real menu bar items and dropdown, then exits with 0 if everything behaved.
    static func selfTest(_ app: AppDelegate) async {
        var failures = 0
        func check(_ what: String, _ ok: Bool) { print(ok ? "PASS " : "FAIL ", what); if !ok { failures += 1 } }
        let model = app.model
        try? await Task.sleep(for: .seconds(3))
        check("one combined item by default", app.buttons.count == 1)
        check("menu bar shows a drawn readout", (app.buttons.first?.image?.size.width ?? 0) > 100)
        check("menu bar item is spoken by VoiceOver", app.buttons.first?.accessibilityLabel()?.contains("CPU") == true)
        app.buttons.first?.performClick(nil)
        try? await Task.sleep(for: .seconds(4))
        check("clicking opens the dropdown", app.isDropdownShown && model.isOpen)
        check("process list fills in", !model.topCPU.isEmpty && !model.topMemory.isEmpty)
        for m in Module.allCases {
            model.selected = m
            try? await Task.sleep(for: .milliseconds(400))
            let size = app.dropdownSize
            let screen = NSScreen.main?.visibleFrame.height ?? 0
            check("\(m.title) page fits the screen (\(Int(size.width)) × \(Int(size.height)))", size.width == 330 && size.height > 200 && size.height < screen)
        }
        app.buttons.first?.performClick(nil)
        try? await Task.sleep(for: .milliseconds(300))
        check("clicking again closes it", !app.isDropdownShown && !model.isOpen)
        model.settings.layout = .separate
        check("separate layout makes one item per reading", app.buttons.count == model.settings.shown.count)
        // A new item needs a moment to be placed in the menu bar before anyone could click it.
        try? await Task.sleep(for: .seconds(1))
        for (i, m) in model.settings.shown.enumerated() {
            app.buttons[i].performClick(nil)
            try? await Task.sleep(for: .milliseconds(500))
            check("separate \(m.title) item opens", app.isDropdownShown)
            check("separate \(m.title) item shows its own page (\(model.selected.title))", model.selected == m)
            if app.isDropdownShown { app.buttons[i].performClick(nil) }
            try? await Task.sleep(for: .milliseconds(200))
        }
        app.buttons[0].performClick(nil)
        try? await Task.sleep(for: .milliseconds(500))
        app.buttons[1].performClick(nil)
        try? await Task.sleep(for: .seconds(1))
        check("one click moves the dropdown to another item", app.isDropdownShown && model.isOpen && model.selected == model.settings.shown[1] && app.dropdownSize.height > 200)
        app.buttons[1].performClick(nil)
        app.buttons[1].performClick(nil)
        try? await Task.sleep(for: .milliseconds(300))
        check("a click that dismisses the dropdown doesn't reopen it", !app.isDropdownShown && !model.isOpen)
        model.settings.shown = []
        check("switching everything off still leaves a way in", app.buttons.count == 1)
        app.showSettings()
        check("settings window opens", NSApp.windows.contains { $0.title == "Pulsebar Settings" && $0.isVisible })
        print(failures == 0 ? "Self-test passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    private static func save(_ view: some View, _ dark: Bool, _ url: URL) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
