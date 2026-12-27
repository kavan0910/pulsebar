import AppKit
import PulsebarCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let model: AppModel
    var buttons: [NSStatusBarButton] { items.compactMap(\.item.button) }
    var isDropdownShown: Bool { popover.isShown }
    var dropdownSize: NSSize { popover.contentSize }
    var dropdownWindow: NSWindow? { popover.contentViewController?.view.window }

    /// The monitor's item. Not in `items`, which holds only the stats.
    let lumen = LumenItem()

    init(model: AppModel) { self.model = model }
    private var items: [(item: NSStatusItem, modules: [Module])] = []
    private let popover = NSPopover()
    /// The item the dropdown hangs from, kept briefly after closing so toggle(_:) can tell a dismissal from a fresh click.
    private weak var anchor: NSStatusBarButton?
    private var closedAt = ContinuousClock.now - .seconds(1)
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        model.onSample = { [weak self] in self?.redraw() }
        model.onSettingsChange = { [weak self] in self?.rebuildItems() }
        lumen.start()
        rebuildItems()
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) { model.saveHistory() }

    /// Opening the app again is the way back in if the menu bar item is hidden behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return false }

    private func rebuildItems() {
        // With nothing switched on, still show one item, or there'd be no way back to Settings.
        let shown = model.settings.shown.isEmpty ? [.cpu] : model.settings.shown
        let wanted = model.settings.layout == .combined ? [shown] : shown.map { [$0] }
        if wanted != items.map(\.modules) {
            popover.close()
            items.forEach { NSStatusBar.system.removeStatusItem($0.item) }
            items = wanted.map { modules in
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.target = self
                item.button?.action = #selector(toggle(_:))
                item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
                return (item, modules)
            }
            lumen.place()
        }
        redraw()
    }

    private func redraw() {
        for (item, modules) in items {
            item.button?.image = MenuBarImage.make(modules, model)
            let text = MenuBarImage.description(modules, model)
            item.button?.toolTip = text
            item.button?.setAccessibilityLabel(text)
        }
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        let sameItem = anchor === sender
        if popover.isShown {
            popover.close()
            if sameItem { return }
        } else if sameItem, ContinuousClock.now - closedAt < .milliseconds(200) {
            // This very click already dismissed the dropdown; opening it again would undo that.
            return
        }
        guard let entry = items.first(where: { $0.item.button === sender }) else { return }
        model.page = model.settings.layout == .separate && !model.settings.shown.isEmpty ? .module(entry.modules[0]) : .overview
        model.monthOffset = 0
        Theme.readContrast()
        model.pointer.over = nil
        let host = NSHostingController(rootView: Dropdown(model: model, close: { [weak self] in self?.popover.close() },
                                                                 openSettings: { [weak self] in self?.popover.close(); self?.showSettings() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        anchor = sender
        model.isOpen = true
        NSApp.activate()
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        closedAt = .now
        // This can arrive after the dropdown has already moved to another item.
        guard !popover.isShown else { return }
        model.isOpen = false
        // Drop the views, so nothing is laid out while the dropdown is hidden.
        popover.contentViewController = nil
    }

    /// Let the settings window go, or its preview would keep redrawing out of sight.
    func windowWillClose(_ notification: Notification) {
        Task { settingsWindow?.contentViewController = nil; settingsWindow = nil }
    }

    func showSettings() {
        model.refreshLoginStatus()
        Theme.readContrast()
        if settingsWindow == nil { settingsWindow = Self.makeSettingsWindow(model); settingsWindow?.delegate = self }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Standard macOS settings: a toolbar of panes, each as tall as it needs to be.
    private static func makeSettingsWindow(_ model: AppModel) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = false
        for pane in SettingsPane.allCases {
            let host = NSHostingController(rootView: SettingsView(model: model, pane: pane))
            host.sizingOptions = .preferredContentSize
            let item = NSTabViewItem(viewController: host)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            tabs.addTabViewItem(item)
        }
        let w = NSWindow(contentViewController: tabs)
        w.title = "Pulsebar Settings"
        w.styleMask = [.titled, .closable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }
}
