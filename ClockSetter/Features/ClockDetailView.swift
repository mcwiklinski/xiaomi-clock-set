import SwiftUI

/// One saved clock: what it shows, how far off it is, Set time, rename and remove.
struct ClockDetailView: View {
    let clockID: UUID
    @Environment(BluetoothService.self) private var bluetooth
    @Environment(ClockStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: ClockDetailModel?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isConfirmingRemove = false

    var body: some View {
        Group {
            if let model, let clock = store.clock(clockID) {
                ClockDetailContent(clock: clock, model: model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store.clock(clockID)?.name ?? "Clock")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("Rename…", systemImage: "pencil") {
                    newName = store.clock(clockID)?.name ?? ""
                    isRenaming = true
                }
                Button("Remove", systemImage: "trash", role: .destructive) {
                    isConfirmingRemove = true
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
        .alert("Rename clock", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Save") { store.rename(clockID, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove \(store.clock(clockID)?.name ?? "this clock")?",
            isPresented: $isConfirmingRemove,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                model?.stop()
                store.remove(clockID)
                dismiss()
            }
        } message: {
            Text("The clock keeps its time. You can add it again later.")
        }
        .task {
            guard model == nil else { return }
            let model = ClockDetailModel(clockID: clockID, bluetooth: bluetooth, store: store)
            self.model = model
            await model.start()
        }
        .onDisappear { model?.stop() }
    }
}

private struct ClockDetailContent: View {
    let clock: SavedClock
    let model: ClockDetailModel
    @State private var isShowingSettings = false

    var body: some View {
        List {
            if model.phase == .connecting {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Connecting…")
                    }
                } footer: {
                    Text("Keep the phone near the clock. This usually takes a few seconds.")
                }
            }

            if case .failed(let message) = model.phase {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Button("Try again") {
                        Task {
                            if model.reading == nil { await model.start() } else { await model.refresh() }
                        }
                    }
                }
            }

            if let reading = model.reading {
                Section("Clock") {
                    LabeledContent("Clock showed", value: reading.clockTime.displayedTimeOfDay)
                        .monospacedDigit()
                    LabeledContent("Difference") {
                        Text(ClockFormatting.drift(reading.drift))
                            .foregroundStyle(abs(reading.drift) > 60 ? .orange : .secondary)
                    }
                    if let battery = model.battery {
                        LabeledContent("Battery", value: "\(battery) %")
                    }
                }

                Section("Room") {
                    LabeledContent("Temperature") {
                        if let sensor = model.sensor {
                            Text(ClockFormatting.temperature(sensor.temperatureCelsius, in: model.unit ?? .celsius))
                        } else if model.sensorUnavailable {
                            Text("—")
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    LabeledContent("Humidity") {
                        if let sensor = model.sensor {
                            Text("\(sensor.humidityPercent) %")
                        } else if model.sensorUnavailable {
                            Text("—")
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                }

                Section {
                    Button {
                        Task { await model.setTime() }
                    } label: {
                        HStack {
                            Spacer()
                            if case .working(let label) = model.phase {
                                ProgressView()
                                Text(label)
                            } else {
                                Text("Set time").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(model.isBusy)
                } footer: {
                    if let message = model.message {
                        Text(message)
                    } else {
                        Text("Sets the clock to this phone's time (\(TimeZone.current.identifier)).")
                    }
                }

                Section("Device") {
                    LabeledContent("Model", value: model.deviceInfo.model ?? "—")
                    LabeledContent("Firmware", value: model.deviceInfo.firmware ?? "—")
                    if let mac = clock.mac {
                        LabeledContent("Address", value: mac)
                    }
                    if let last = clock.lastSync {
                        LabeledContent("Last synced", value: ClockFormatting.when(last.date))
                    }
                }

                Section {
                    NavigationLink {
                        HistoryView(clockID: clock.id)
                    } label: {
                        Label("History", systemImage: "chart.xyaxis.line")
                    }
                    Button {
                        isShowingSettings = true
                    } label: {
                        Label("Advanced settings", systemImage: "gearshape")
                    }
                } footer: {
                    Text("History: the hourly temperature and humidity the clock has stored. Advanced settings: °C/°F, 12/24-hour time and the comfort range.")
                }

                #if DEBUG
                Section {
                    Button("Set to 12:34 (test)") {
                        Task { await model.setTestTime() }
                    }
                    .disabled(model.isBusy)
                } header: {
                    Text("Testing")
                } footer: {
                    Text("Writes a wrong time on purpose, so you can see the clock react. Then tap Set time.")
                }
                #endif
            }
        }
        .refreshable {
            await model.refresh()
        }
        // A sheet, not a pushed page: the clock screen stays put, so the connection stays open.
        .sheet(isPresented: $isShowingSettings) {
            ClockSettingsView(clockName: clock.name, model: model)
        }
    }
}
