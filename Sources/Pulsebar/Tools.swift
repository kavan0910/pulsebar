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

    /// Saves pictures of every page, Settings and the menu bar readout with live data, then rare cases with made-up data.
    static func render(to folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let model = AppModel(settings: Settings(), history: History(), persists: false)
        for _ in 0..<12 { await model.sampleOnce(); try await Task.sleep(for: .milliseconds(400)) }
        for _ in 0..<2 {
            for m in [Module.cpu, .network, .disk] { await model.collectProcesses(for: .module(m)) }
            try await Task.sleep(for: .seconds(1))
        }
        func picture(_ page: Page, _ name: String, _ model: AppModel, _ look: NSAppearance.Name) throws {
            model.page = page
            try save(Dropdown(model: model), look, folder.appending(path: name + ".png"))
        }
        for (suffix, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for p in model.pages() { try picture(p, "\(p.title.lowercased())-\(suffix)", model, look) }
            for pane in SettingsPane.allCases { try save(SettingsView(model: model, pane: pane), look, folder.appending(path: "settings-\(pane.rawValue)-\(suffix).png")) }
            let bar = MenuBarImage.make(Module.allCases, model)
            try save(Image(nsImage: bar).renderingMode(.template).foregroundStyle(.primary).padding(4), look, folder.appending(path: "menubar-\(suffix).png"))
        }
        try Examples.render(from: model.snapshot, picture) { model, name in
            try save(Image(nsImage: MenuBarImage.make(Module.allCases, model)).renderingMode(.template).foregroundStyle(.primary).padding(4), .darkAqua, folder.appending(path: name + ".png"))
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
        check("the combined item opens on the overview", model.page == .overview)
        for p in [.overview] + Module.allCases.map(Page.module) {
            model.page = p
            try? await Task.sleep(for: .milliseconds(400))
            let size = app.dropdownSize
            let screen = NSScreen.main?.visibleFrame.height ?? 0
            check("\(p.title) page fits the screen without resizing (\(Int(size.width)) × \(Int(size.height)))", size == Dropdown.size && size.height < min(screen, 700))
        }
        model.page = .overview
        press(app, 125, "\u{F701}")
        try? await Task.sleep(for: .milliseconds(200))
        check("the down arrow moves to the next page (\(model.page.title))", model.page == .module(.cpu))
        press(app, 20, "3", .command)
        try? await Task.sleep(for: .milliseconds(200))
        check("⌘3 opens the third page (\(model.page.title))", model.page == model.pages()[2])
        press(app, 123, "\u{F702}"); press(app, 123, "\u{F702}")
        try? await Task.sleep(for: .milliseconds(200))
        check("the left arrow inspects earlier readings", (model.pointer.time ?? 1) < 1)
        model.page = .overview
        try? await Task.sleep(for: .milliseconds(300))
        // The middle of the memory lane's graph, so this also shows that inspecting doesn't swallow clicks.
        click(app, CGPoint(x: 320, y: 262))
        try? await Task.sleep(for: .milliseconds(300))
        check("clicking a lane opens its page (\(model.page.title))", model.page == .module(model.snapshot.gpu == nil ? .sensors : .memory))
        press(app, 53, "\u{1B}")
        try? await Task.sleep(for: .milliseconds(300))
        check("Escape closes the dropdown", !app.isDropdownShown && !model.isOpen)
        app.buttons.first?.performClick(nil)
        check("an old process list is never shown again", model.topCPU.isEmpty && model.measured.isEmpty)
        try? await Task.sleep(for: .milliseconds(500))
        check("opening again starts from the overview", app.isDropdownShown && model.page == .overview && model.pointer.time == nil)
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
            check("separate \(m.title) item shows its own page (\(model.page.title))", model.page == .module(m))
            if app.isDropdownShown { app.buttons[i].performClick(nil) }
            try? await Task.sleep(for: .milliseconds(200))
        }
        app.buttons[0].performClick(nil)
        try? await Task.sleep(for: .milliseconds(500))
        app.buttons[1].performClick(nil)
        try? await Task.sleep(for: .seconds(1))
        check("one click moves the dropdown to another item", app.isDropdownShown && model.isOpen && model.page == .module(model.settings.shown[1]) && app.dropdownSize == Dropdown.size)
        app.buttons[1].performClick(nil)
        app.buttons[1].performClick(nil)
        try? await Task.sleep(for: .milliseconds(300))
        check("a click that dismisses the dropdown doesn't reopen it", !app.isDropdownShown && !model.isOpen)
        model.settings.shown = []
        check("switching everything off still leaves a way in", app.buttons.count == 1)
        app.showSettings()
        check("settings window opens", NSApp.windows.contains { $0.title == "Pulsebar Settings" && $0.isVisible })
        weak let settings = NSApp.windows.first { $0.title == "Pulsebar Settings" }
        settings?.close()
        try? await Task.sleep(for: .seconds(1))
        check("closing settings leaves nothing behind", settings?.contentViewController == nil)
        print(failures == 0 ? "Self-test passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Clicks a point in the open dropdown, measured from its top left.
    private static func click(_ app: AppDelegate, _ p: CGPoint) {
        guard let window = app.dropdownWindow, let view = window.contentViewController?.view ?? window.contentView else { return }
        let place = view.convert(CGPoint(x: p.x, y: view.isFlipped ? p.y : view.bounds.height - p.y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let e = NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.sendEvent(e)
        }
    }

    /// Sends a key press to the open dropdown, the way the keyboard would.
    private static func press(_ app: AppDelegate, _ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
        guard let window = app.dropdownWindow else { return }
        let flags = characters.unicodeScalars.first!.value >= 0xF700 ? modifiers.union([.function, .numericPad]) : modifiers
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
        NSApp.sendEvent(e)
    }

    private static func save(_ view: some View, _ look: NSAppearance.Name, _ url: URL) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: look)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        // Twice the points, as on a Retina display.
        let size = host.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
