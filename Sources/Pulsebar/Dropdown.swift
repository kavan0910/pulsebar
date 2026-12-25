import PulsebarCore
import SwiftUI

/// The rail of pages on the left, the chosen page on the right. Always the same size, so nothing jumps.
struct Dropdown: View {
    static let size = CGSize(width: 512, height: 604)
    @Bindable var model: AppModel
    var close: () -> Void = {}
    var openSettings: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            rail.frame(width: 128).padding(.vertical, 8)
            ScrollView { PageView(model: model).padding(16) }
                // A new page starts from its top.
                .id(model.page)
                .scrollBounceBehavior(.basedOnSize)
                .background(LinearGradient(colors: [Theme.pageTop, Theme.page], startPoint: .top, endPoint: .center))
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.track) }
                .padding([.vertical, .trailing], 8)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background { shortcuts }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            let findings = model.findings
            ForEach(Array(model.pages().enumerated()), id: \.element) { i, p in
                RailButton(title: p.title, symbol: p.symbol, id: p.title, pointer: model.pointer, isSelected: model.page == p,
                           level: findings.first { $0.kind.page == p }?.level, selection: selection) { select(p) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))).help("\(p.title)  ⌘\(i + 1)")
            }
            Spacer()
            RailButton(title: "Activity", symbol: "arrow.up.forward.app", id: "activity", pointer: model.pointer, selection: selection) {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")); close()
            }
            .help("Open Activity Monitor").accessibilityLabel("Open Activity Monitor")
            RailButton(title: "Settings", symbol: "gearshape", id: "settings", pointer: model.pointer, selection: selection, action: openSettings)
                .keyboardShortcut(",").help("Settings  ⌘,")
            RailButton(title: "Quit", symbol: "power", id: "quit", pointer: model.pointer, selection: selection) { NSApp.terminate(nil) }
                .keyboardShortcut("q").help("Quit Pulsebar  ⌘Q").accessibilityLabel("Quit Pulsebar")
        }
        .padding(.horizontal, 8)
    }

    private func select(_ p: Page) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { model.page = p } }

    private func step(_ by: Int) {
        let pages = model.pages(), i = pages.firstIndex(of: model.page) ?? 0
        select(pages[(i + by + pages.count) % pages.count])
    }

    /// Moves the graph cursor one reading at a time.
    private func inspect(_ by: Int) {
        let line = Timeline(model.history, model.page == .overview ? .live : model.range, limit: model.page == .overview ? 60 : .max)
        let i = model.pointer.time.map { line.index($0) + by } ?? line.slots - 1
        model.pointer.time = line.fraction(min(max(i, 0), line.slots - 1))
    }

    /// Keys with no button of their own.
    private var shortcuts: some View {
        ZStack {
            Button("Previous page") { step(-1) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("Next page") { step(1) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("Earlier reading") { inspect(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Later reading") { inspect(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Close", action: close).keyboardShortcut(.cancelAction)
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

extension Finding.Kind {
    var page: Page {
        switch self { case .memory: .module(.memory); case .temperature: .module(.sensors); case .disk: .module(.disk); case .battery: .module(.battery); case .cpu: .module(.cpu) }
    }
}

private struct RailButton: View {
    let title: String, symbol: String, id: String
    let pointer: Pointer
    var isSelected = false
    var level: Finding.Level?
    let selection: Namespace.ID
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Theme.signal) : AnyShapeStyle(.secondary))
                Text(title).font(.system(size: 12, weight: isSelected ? .semibold : .regular)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                if let s = level?.symbol { Image(systemName: s).font(.system(size: 10)).foregroundStyle(Theme.color(level)).accessibilityLabel("Needs attention") }
            }
            .foregroundStyle(.primary).padding(.horizontal, 6).frame(height: 30)
            .background {
                if isSelected { RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(0.1)).matchedGeometryEffect(id: "selection", in: selection) }
                else if pointer.over == id { RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(0.05)) }
            }
            .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(PressStyle()).onHover { pointer.over = $0 ? id : pointer.over == id ? nil : pointer.over }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
