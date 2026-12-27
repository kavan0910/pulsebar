import AppKit
import PulsebarCore
import SwiftUI

/// What the Lumen item and its popover show. Separate from AppModel: every read talks to the monitor, so it isn't sampled.
@Observable final class LumenModel {
    /// Nil until the first read, and after a failure.
    private(set) var values: [LumenControl: Int]?
    private(set) var failure: LumenFailure?
    private(set) var isReading = false

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored let client: LumenClient
    @ObservationIgnored private var writes = LumenWrites()
    @ObservationIgnored private var isDragging = false
    /// Counts changes made here, so a read that started before one is thrown away.
    @ObservationIgnored private var revision = 0
    /// A read was asked for, or thrown away, while it couldn't be used.
    @ObservationIgnored private var readAgain = false

    /// `--lumen <url>` points the app at a different server, for testing.
    static var launchURL: URL {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--lumen"), i + 1 < a.count, let url = URL(string: a[i + 1]), url.host() != nil { return url }
        return URL(string: "http://127.0.0.1:4340")!
    }

    init(base: URL = LumenModel.launchURL) { client = LumenClient(base: base) }

    /// Reads now, then slowly, to notice changes made elsewhere.
    func start() {
        Task {
            while !Task.isCancelled {
                read()
                try? await Task.sleep(for: .seconds(60), tolerance: .seconds(6))
            }
        }
    }

    func read() {
        guard !isReading, !isDragging, writes.isIdle else { readAgain = true; return }
        isReading = true
        readAgain = false
        let started = revision
        Task {
            let result: Result<[LumenControl: Int], LumenFailure>
            do throws(LumenFailure) { result = .success(try await client.read()) } catch { result = .failure(error) }
            isReading = false
            // Never move a slider under the pointer, or back to a value from before a write.
            if started != revision || isDragging || !writes.isIdle { readAgain = true }
            else {
                switch result {
                case .success(let v): values = v; failure = nil; onChange()
                case .failure(let f): fail(f)
                }
            }
            if readAgain, !isDragging, writes.isIdle { read() }
        }
    }

    func set(_ control: LumenControl, _ value: Int) {
        guard let old = values?[control], old != value else { return }
        values?[control] = value
        revision += 1
        writes.set(control, value)
        onChange()
        send()
    }

    func drag(_ active: Bool) {
        isDragging = active
        if !active, readAgain, writes.isIdle { read() }
    }

    private func send() {
        guard let write = writes.next() else { return }
        Task {
            do throws(LumenFailure) {
                try await client.write(write.control, write.value)
                writes.finish()
                if !writes.isIdle { send() }
                // The monitor's own word on where it ended up.
                else if readAgain, !isDragging { read() }
            } catch {
                writes.finish()
                fail(error)
                read()
            }
        }
    }

    private func fail(_ f: LumenFailure) {
        failure = f
        values = nil
        writes.clear()
        // The sliders are gone, so no drag will report that it ended.
        isDragging = false
        revision += 1
        onChange()
    }

    /// Made-up state, for pictures.
    func show(_ values: [LumenControl: Int]?, _ failure: LumenFailure? = nil) { self.values = values; self.failure = failure }

    /// Spoken by VoiceOver. Not a tooltip: one that changes while it is showing can be left stuck on screen.
    var description: String {
        if let failure { return failure.message }
        guard let values else { return "Lumen: reading the monitor" }
        let parts = LumenControl.allCases.compactMap { c in values[c].map { "\(c.rawValue) \($0)%" } }
        return "Lumen: " + (parts.isEmpty ? "no controls reported" : parts.joined(separator: ", "))
    }

    /// The menu bar readout, a template image like the stats.
    var menuBarImage: NSImage {
        let text = values?[.brightness].map { "\($0)%" } ?? "–"
        let attributes: [NSAttributedString.Key: Any] = [.font: MenuBarImage.valueFont, .foregroundColor: NSColor.black]
        let sun = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))!
        let edge = MenuBarImage.edge, height = MenuBarImage.height, space: CGFloat = 3
        // Room for the widest reading, so the item never changes width.
        let width = ceil(2 * edge + sun.size.width + space + "100%".size(withAttributes: attributes).width)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            sun.draw(in: NSRect(x: edge, y: (height - sun.size.height) / 2, width: sun.size.width, height: sun.size.height))
            text.draw(at: NSPoint(x: edge + sun.size.width + space, y: (height - text.size(withAttributes: attributes).height) / 2), withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The second menu bar item and its popover.
final class LumenItem: NSObject, NSPopoverDelegate {
    let model = LumenModel()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    /// When the popover last closed, so toggle() can tell a dismissal from a fresh click.
    private var closedAt = ContinuousClock.now - .seconds(1)

    var button: NSStatusBarButton? { item?.button }
    var isShown: Bool { popover.isShown }
    var window: NSWindow? { popover.contentViewController?.view.window }

    func start() {
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        model.onChange = { [weak self] in self?.redraw() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        model.start()
    }

    /// Makes the item afresh. New items go to the left, so calling this after the stats items keeps it beside them.
    func place() {
        popover.close()
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        button?.target = self
        button?.action = #selector(toggle)
        button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        redraw()
    }

    private func redraw() {
        button?.image = model.menuBarImage
        button?.setAccessibilityLabel(model.description)
    }

    @objc private func refresh() { model.read() }

    @objc private func toggle() {
        if popover.isShown { popover.close(); return }
        // This very click already dismissed the popover; opening it again would undo that.
        guard let button, ContinuousClock.now - closedAt >= .milliseconds(200) else { return }
        Theme.readContrast()
        let host = NSHostingController(rootView: LumenView(model: model, close: { [weak self] in self?.popover.close() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        window?.makeKey()
        model.read()
    }

    func popoverDidClose(_ notification: Notification) {
        closedAt = .now
        // A drag cut short by closing never reports that it ended.
        model.drag(false)
        popover.contentViewController = nil
    }
}

struct LumenView: View {
    let model: LumenModel
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Monitor").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if let failure = model.failure {
                Text(failure.message).font(.system(size: 12)).foregroundStyle(Theme.ink)
                Button("Try again") { model.read() }.disabled(model.isReading)
            } else if let values = model.values {
                ForEach(LumenControl.allCases.filter { values[$0] != nil }, id: \.self) { row($0, values[$0] ?? 0) }
            } else {
                Text("Reading the monitor…").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
            // Only once the server has answered.
            if model.failure == .noMonitor || model.values != nil {
                Button("Open Lumen") { NSWorkspace.shared.open(model.client.base); close() }
            }
        }
        .padding(16)
        .frame(width: 280, alignment: .leading)
        .background(LinearGradient(colors: [Theme.pageTop, Theme.page], startPoint: .top, endPoint: .bottom))
        .tint(Theme.signal)
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private func row(_ control: LumenControl, _ value: Int) -> some View {
        let title = control.rawValue.capitalized
        return HStack(spacing: 8) {
            Image(systemName: control == .brightness ? "sun.max.fill" : "speaker.wave.2.fill").font(.system(size: 13))
                .foregroundStyle(Theme.quiet).frame(width: 18).accessibilityHidden(true)
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.ink).frame(width: 64, alignment: .leading).accessibilityHidden(true)
            // No `step:`, which would draw tick marks.
            Slider(value: Binding(get: { Double(value) }, set: { model.set(control, Int($0.rounded())) }), in: 0...100) { Text(title) }
                onEditingChanged: { model.drag($0) }
                .labelsHidden().accessibilityValue("\(value)%")
            Text("\(value)%").font(Theme.figure(13)).foregroundStyle(Theme.ink).frame(width: 38, alignment: .trailing).accessibilityHidden(true)
        }
    }
}
