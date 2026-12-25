import PulsebarCore
import SwiftUI

/// A quiet button that lights up under the pointer.
struct PillButton<Label: View>: View {
    let id: String, pointer: Pointer
    var selected = false
    let action: () -> Void
    @ViewBuilder let label: Label
    var body: some View {
        Button(action: action) {
            label.background(selected ? Theme.track : pointer.over == id ? Theme.hover : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(PressStyle()).onHover { pointer.over = $0 ? id : pointer.over == id ? nil : pointer.over }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

/// The top of a detail page: what's going on in words, and the one figure that matters.
struct Hero<Figure: View>: View {
    let title: String, detail: String
    var finding: Finding?
    @ViewBuilder let figure: Figure
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                StateTitle(title: title, level: finding?.level, size: 17)
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            figure.foregroundStyle(Theme.color(finding?.level)).lineLimit(1).layoutPriority(1)
        }
        .frame(height: 52)
        .accessibilityElement(children: .combine)
    }
}

struct StateTitle: View {
    let title: String, level: Finding.Level?, size: CGFloat
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let s = level?.symbol { Image(systemName: s).font(.system(size: size - 3)).accessibilityLabel(level == .urgent ? "Urgent" : "Warning") }
            Text(title).font(.system(size: size, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Theme.color(level))
    }
}

struct BigFigure: View {
    let value: String
    var unit = ""
    init(_ value: String, unit: String = "") { self.value = value; self.unit = unit }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value).font(Theme.figure(42)).tracking(-0.8)
            if !unit.isEmpty { Text(unit).font(Theme.figure(20)).foregroundStyle(Theme.quiet) }
        }
    }
}

struct Titled<Content: View>: View {
    let title: String
    var note = ""
    @ViewBuilder let content: Content
    init(_ title: String, note: String = "", @ViewBuilder content: () -> Content) { self.title = title; self.note = note; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(note).font(.system(size: 11)).foregroundStyle(Theme.quiet)
            }
            content
        }
    }
}

struct Fact: Identifiable {
    var label: String, value: String, help = "", color: Color?, level: Finding.Level?
    var id: String { label }
    init(_ label: String, _ value: String, help: String = "", color: Color? = nil, level: Finding.Level? = nil) {
        self.label = label; self.value = value; self.help = help; self.color = color; self.level = level
    }
}

/// Secondary readings, three to a row, or four when that saves leaving one alone.
struct Facts: View {
    let items: [Fact]
    init(_ items: [Fact?]) { self.items = items.compactMap(\.self) }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: items.count == 4 ? 4 : 3), alignment: .leading, spacing: 12) {
            ForEach(items) { f in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if let c = f.color { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 8, height: 8) }
                        Text(f.label).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    }
                    HStack(spacing: 4) {
                        if let s = f.level?.symbol { Image(systemName: s).font(.system(size: 11)) }
                        Text(f.value).font(Theme.figure(14))
                    }
                    .foregroundStyle(Theme.color(f.level))
                }
                .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                .help(f.help).accessibilityElement(children: .combine).accessibilityHint(f.help)
            }
        }
    }
}

/// A level bar made of parts, with small gaps between them.
struct Meter: View {
    let parts: [(Double, Color)]
    var body: some View {
        Canvas { context, size in
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 3), with: .color(Theme.track))
            var x: CGFloat = 0
            for (f, color) in parts where f > 0 {
                let w = size.width * min(f, 1)
                context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: max(2, w - (parts.count > 1 ? 1.5 : 0)), height: size.height), cornerRadius: 3), with: .color(color))
                x += w
            }
        }
        .frame(height: 10).accessibilityHidden(true)
    }
}

struct ProcessList: View {
    let title: String, items: [ProcessUsage], isMeasured: Bool, empty: String
    var note = ""
    /// What the bar behind each row compares.
    let weight: (ProcessUsage) -> Double
    let values: (ProcessUsage) -> [String]
    var columns: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if columns.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(Theme.quiet) }
                ForEach(columns, id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Theme.quiet).frame(width: 74, alignment: .trailing) }
            }
            if items.isEmpty { Text(isMeasured ? empty : "Measuring…").font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(height: 24) }
            let top = max(items.map(weight).max() ?? 0, .leastNonzeroMagnitude)
            VStack(spacing: 2) {
                ForEach(items) { p in
                    HStack(spacing: 7) {
                        ProcessIcon(pid: p.id)
                        Text(p.name).truncationMode(.middle).font(.system(size: 12)).help(p.name)
                        Spacer(minLength: 8)
                        ForEach(Array(values(p).enumerated()), id: \.offset) { _, v in
                            Text(v).font(Theme.figure(12)).frame(width: columns.isEmpty ? nil : 74, alignment: .trailing).fixedSize(horizontal: columns.isEmpty, vertical: false)
                        }
                    }
                    .foregroundStyle(Theme.ink).lineLimit(1).padding(.horizontal, 6).frame(height: 24)
                    .background(alignment: .leading) {
                        GeometryReader { g in if weight(p) / top > 0.03 { RoundedRectangle(cornerRadius: 5).fill(Theme.signal.opacity(0.13)).frame(width: g.size.width * weight(p) / top) } }
                    }
                    .accessibilityElement().accessibilityLabel(p.name)
                    .accessibilityValue(columns.isEmpty ? values(p).joined() : zip(columns, values(p)).map { "\($0) \($1)" }.joined(separator: ", "))
                }
            }
            .padding(.horizontal, -6)
        }
        // Reserve the full list's height, so the page doesn't move as processes come and go.
        .frame(height: 148, alignment: .top)
    }
}

/// The icon of the app a process belongs to, helpers included. Background tools get a plain symbol.
private struct ProcessIcon: View {
    let pid: Int32
    private static var cache: [String: NSImage] = [:]
    var body: some View {
        if let icon = Self.icon(pid) { Image(nsImage: icon).resizable().frame(width: 16, height: 16).accessibilityHidden(true) }
        else { Image(systemName: "terminal").font(.system(size: 11)).foregroundStyle(Theme.quiet).frame(width: 16, height: 16).accessibilityHidden(true) }
    }
    private static func icon(_ pid: Int32) -> NSImage? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        guard let end = path.range(of: ".app/") else { return nil }
        let app = String(path[..<end.upperBound])
        if let known = cache[app] { return known }
        if cache.count > 100 { cache = [:] }
        let icon = NSWorkspace.shared.icon(forFile: app)
        cache[app] = icon
        return icon
    }
}
