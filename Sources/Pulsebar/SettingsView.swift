import PulsebarCore
import SwiftUI

enum SettingsPane: String, CaseIterable {
    case menuBar, alerts, clocks, general
    var title: String { switch self { case .menuBar: "Menu bar"; case .alerts: "Alerts"; case .clocks: "Clocks"; case .general: "General" } }
    var symbol: String { switch self { case .menuBar: "menubar.rectangle"; case .alerts: "bell"; case .clocks: "clock"; case .general: "gearshape" } }
    var height: CGFloat { switch self { case .menuBar: 560; case .alerts: 350; case .clocks: 440; case .general: 200 } }
}

struct SettingsView: View {
    @Bindable var model: AppModel
    let pane: SettingsPane

    var body: some View {
        Form {
            switch pane {
            case .menuBar: menuBar
            case .alerts: alerts
            case .clocks: clocks
            case .general: general
            }
        }
        .formStyle(.grouped).scrollDisabled(pane != .clocks).tint(Theme.signal)
        .frame(width: 480, height: pane.height)
    }

    @ViewBuilder private var menuBar: some View {
        Section {
            let shown = model.settings.shown.isEmpty ? [.cpu] : model.settings.shown
            Image(nsImage: MenuBarImage.make(shown, model)).renderingMode(.template).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 32).accessibilityLabel("Preview: \(MenuBarImage.description(shown, model))")
        } header: { Text("Preview") }
        Section("Show") {
            ForEach(Module.allCases) { m in Toggle(isOn: shown(m)) { HStack(spacing: 8) { Image(systemName: m.symbol).frame(width: 22); Text(m.title) } } }
        }
        Section {
            Picker("Layout", selection: $model.settings.layout) {
                Text("One combined item").tag(Settings.Layout.combined)
                Text("Separate items").tag(Settings.Layout.separate)
            }
            Toggle("Small graphs", isOn: $model.settings.graphs)
        }
    }

    @ViewBuilder private var alerts: some View {
        Section {
            rule("CPU stays above", $model.settings.alerts.cpuOn, $model.settings.alerts.cpuPercent, 50...100, 5) { "\(Int($0))%" }
            Toggle("Memory is running low", isOn: $model.settings.alerts.memoryOn)
            rule("Chip is hotter than", $model.settings.alerts.temperatureOn, $model.settings.alerts.temperatureCelsius, 60...110, 5) { Format.temperature($0, fahrenheit: model.settings.fahrenheit) }
            rule("Free disk space is under", $model.settings.alerts.diskOn, $model.settings.alerts.diskFreeGB, 5...200, 5) { "\(Int($0)) GB" }
            rule("Battery falls to", $model.settings.alerts.batteryOn, $model.settings.alerts.batteryPercent, 5...50, 5) { "\(Int($0))%" }
        } header: { Text("Notify me when") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("The dropdown uses the same limits to point out problems, even when an alert is off.").foregroundStyle(.secondary).multilineTextAlignment(.leading)
                if model.notificationsBlocked { Label("Notifications are off for Pulsebar. Turn them on in System Settings, under Notifications.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.urgent) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var clocks: some View {
        Section("Add a city") {
            TextField("Search", text: $model.citySearch, prompt: Text("Paris, Tokyo, New York"))
            ForEach(matches, id: \.self) { id in
                HStack {
                    Text(ClockPage.city(id))
                    Text(id.split(separator: "/").first.map(String.init) ?? "").foregroundStyle(.secondary)
                    Spacer()
                    Button("Add") { model.settings.cities.append(id); model.citySearch = "" }.accessibilityLabel("Add \(ClockPage.city(id))")
                }
            }
            if !model.citySearch.isEmpty, matches.isEmpty { Text("No city found. Try the largest city in the same time zone.").foregroundStyle(.secondary) }
        }
        Section("World clocks") {
            if model.settings.cities.isEmpty { Text("No cities yet").foregroundStyle(.secondary) }
            ForEach(model.settings.cities, id: \.self) { c in
                HStack {
                    Text(ClockPage.city(c)); Spacer()
                    Button("Remove") { model.settings.cities.removeAll { $0 == c } }.accessibilityLabel("Remove \(ClockPage.city(c))")
                }
            }
        }
    }
    private var matches: [String] {
        let q = model.citySearch.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return Array(TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") && !model.settings.cities.contains($0) && $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(q) }.prefix(5))
    }

    @ViewBuilder private var general: some View {
        Section {
            Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
            if let e = model.loginError { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.urgent) }
        }
        Section {
            Picker("Update every", selection: $model.settings.interval) { Text("1 second").tag(1.0); Text("2 seconds").tag(2.0); Text("5 seconds").tag(5.0) }
            Picker("Temperature", selection: $model.settings.fahrenheit) { Text("Celsius").tag(false); Text("Fahrenheit").tag(true) }
        }
    }

    private func shown(_ m: Module) -> Binding<Bool> {
        Binding(get: { model.settings.shown.contains(m) }, set: { on in
            // Keep the standard order whichever order they're switched on in.
            model.settings.shown = Module.allCases.filter { $0 == m ? on : model.settings.shown.contains($0) }
        })
    }

    private func rule(_ title: String, _ on: Binding<Bool>, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ text: @escaping (Double) -> String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(text(value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary).accessibilityHidden(true)
            Stepper(title, value: value, in: range, step: step).labelsHidden().accessibilityValue(text(value.wrappedValue))
            Toggle(title, isOn: on).labelsHidden()
        }
    }
}
