import SwiftUI

/// Advanced settings of one clock: °C/°F and 12/24-hour time, plus the comfort range (read only).
/// Shown as a sheet over the clock screen and uses its connection (`ClockDetailModel`).
struct ClockSettingsView: View {
    let clockName: String
    let model: ClockDetailModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if case .working(let label) = model.phase {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(label).foregroundStyle(.secondary)
                        }
                    }
                }
                if case .failed(let message) = model.phase {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                displaySection
                comfortSection
            }
            .navigationTitle("Advanced settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await model.loadComfort() }
        }
    }

    // MARK: - Display

    private var displaySection: some View {
        Section {
            if let unit = model.unit {
                Picker("Temperature", selection: Binding(
                    get: { unit },
                    set: { newUnit in Task { await model.setUnit(newUnit) } }
                )) {
                    Text("°C").tag(LYWSD02.TemperatureUnit.celsius)
                    Text("°F").tag(LYWSD02.TemperatureUnit.fahrenheit)
                }
                .pickerStyle(.segmented)
                .disabled(model.isBusy)
            }
            if let format = model.timeFormat {
                Picker("Time", selection: Binding(
                    get: { format },
                    set: { newFormat in Task { await model.setTimeFormat(newFormat) } }
                )) {
                    Text("24-hour").tag(LYWSD02.TimeFormat.twentyFourHour)
                    Text("12-hour").tag(LYWSD02.TimeFormat.twelveHour)
                }
                .pickerStyle(.segmented)
                .disabled(model.isBusy)
            }
        } header: {
            Text("\(clockName) shows")
        } footer: {
            Text("Syncing keeps the format you choose here.")
        }
    }

    // MARK: - Comfort range (read only)

    @ViewBuilder
    private var comfortSection: some View {
        Section {
            if let comfort = model.comfort {
                LabeledContent("Temperature",
                               value: String(format: "%.1f – %.1f °C", comfort.temperatureLow, comfort.temperatureHigh))
                LabeledContent("Humidity", value: "\(comfort.humidityLow) – \(comfort.humidityHigh) %")
            } else if model.comfortUnavailable {
                Text("This clock didn't report a comfort range.")
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading…").foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Comfort range")
        } footer: {
            Text("The temperature and humidity the clock treats as comfortable, as read from the clock. It can't be changed: these clocks ignore changes to it. The 12/24-hour setting and this range were found by people studying the clock's Bluetooth protocol; Xiaomi doesn't document them.")
        }
    }
}
