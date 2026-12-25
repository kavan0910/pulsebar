import PulsebarCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            SwiftUI.Section("Menu bar") {
                Picker("Layout", selection: $model.settings.layout) {
                    Text("One combined item").tag(Settings.Layout.combined)
                    Text("Separate items").tag(Settings.Layout.separate)
                }
                Toggle("Show small graphs", isOn: $model.settings.graphs)
                ForEach(Module.allCases) { m in Toggle(isOn: shown(m)) { Label(m.title, systemImage: m.symbol) } }
            }
            SwiftUI.Section("General") {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                if let e = model.loginError { Text(e).foregroundStyle(.red) }
                Picker("Update every", selection: $model.settings.interval) {
                    Text("1 second").tag(1.0); Text("2 seconds").tag(2.0); Text("5 seconds").tag(5.0)
                }
                Picker("Temperature", selection: $model.settings.fahrenheit) { Text("Celsius").tag(false); Text("Fahrenheit").tag(true) }
            }
            SwiftUI.Section("Notify me when") {
                rule("CPU stays above", $model.settings.alerts.cpuOn, $model.settings.alerts.cpuPercent, 50...100, 5) { "\(Int($0))%" }
                Toggle("Memory is under pressure", isOn: $model.settings.alerts.memoryOn)
                rule("Chip is hotter than", $model.settings.alerts.temperatureOn, $model.settings.alerts.temperatureCelsius, 60...110, 5) {
                    Format.temperature($0, fahrenheit: model.settings.fahrenheit) }
                rule("Free disk space is under", $model.settings.alerts.diskOn, $model.settings.alerts.diskFreeGB, 5...200, 5) { "\(Int($0)) GB" }
                rule("Battery falls to", $model.settings.alerts.batteryOn, $model.settings.alerts.batteryPercent, 5...50, 5) { "\(Int($0))%" }
                if model.notificationsBlocked { Text("Notifications are off for Pulsebar. Turn them on in System Settings, under Notifications.").foregroundStyle(.red) }
            }
            SwiftUI.Section("World clocks") {
                ForEach(model.settings.cities, id: \.self) { c in
                    HStack {
                        Text(ClockPage.city(c)); Spacer()
                        Button("Remove") { model.settings.cities.removeAll { $0 == c } }.accessibilityLabel("Remove \(ClockPage.city(c))")
                    }
                }
                Picker("Add a city", selection: Binding(get: { "" }, set: { if !$0.isEmpty { model.settings.cities.append($0) } })) {
                    Text("Choose…").tag("")
                    ForEach(TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") && !model.settings.cities.contains($0) }, id: \.self) {
                        Text($0.replacingOccurrences(of: "_", with: " ")).tag($0)
                    }
                }
            }
        }
        .formStyle(.grouped).frame(width: 460, height: 620)
    }

    private func shown(_ m: Module) -> Binding<Bool> {
        Binding(get: { model.settings.shown.contains(m) }, set: { on in
            // Keep the standard order whichever order they're switched on in.
            model.settings.shown = Module.allCases.filter { $0 == m ? on : model.settings.shown.contains($0) }
        })
    }

    @ViewBuilder private func rule(_ title: String, _ on: Binding<Bool>, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ text: @escaping (Double) -> String) -> some View {
        Toggle(title, isOn: on)
        if on.wrappedValue { Stepper(value: value, in: range, step: step) { Text(text(value.wrappedValue)).monospacedDigit() } }
    }
}
