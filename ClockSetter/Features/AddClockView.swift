import SwiftUI

/// Sheet for adding a clock: nearby clocks, strongest signal first. Tap one, name it, done.
struct AddClockView: View {
    @Environment(BluetoothService.self) private var bluetooth
    @Environment(ClockStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var selected: DiscoveredClock?
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                if let problem = bluetooth.problem {
                    Section {
                        BluetoothProblemView(problem: problem, state: bluetooth.state)
                    }
                }

                Section {
                    if bluetooth.clocks.isEmpty {
                        HStack(spacing: 12) {
                            if bluetooth.isScanning { ProgressView() }
                            Text(bluetooth.isScanning ? "Looking for clocks…" : "Not scanning")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(bluetooth.clocks) { clock in
                        let row = ScanRow(
                            clock: clock,
                            savedName: store.clock(clock.id)?.name,
                            isNearest: bluetooth.clocks.count > 1 && clock.id == bluetooth.clocks.first?.id
                        )
                        if row.savedName == nil {
                            Button {
                                name = ""
                                selected = clock
                            } label: {
                                row
                            }
                        } else {
                            // A plain row, not a disabled button: disabled rows fade to unreadable grey.
                            row
                        }
                    }
                } header: {
                    Text("Nearby clocks")
                } footer: {
                    Text("Hold the phone next to the clock you want to add: the nearest one is at the top. If a clock is missing, close the web tool in Chrome. While it's open, the clock stays connected to the computer.")
                }
            }
            .navigationTitle("Add clock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Name this clock", isPresented: isNaming) {
                TextField("e.g. Kitchen", text: $name)
                Button("Add") {
                    if let selected {
                        store.add(id: selected.id, name: name, mac: selected.mac)
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let selected {
                    Text([selected.displayName, selected.model].compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
        .onAppear { bluetooth.startScan() }
        .onDisappear { bluetooth.stopScan() }
    }

    private var isNaming: Binding<Bool> {
        Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })
    }
}

/// One nearby clock. Uses `Color.primary` / `Color.secondary` explicitly: inside a List button,
/// the hierarchical `.primary` / `.secondary` styles turn into the blue tint, which is hard to read
/// on the dark-mode row background.
private struct ScanRow: View {
    let clock: DiscoveredClock
    let savedName: String?
    let isNearest: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: savedName == nil ? "plus.circle.fill" : "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(savedName == nil ? Color.accentColor : Color.green)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(savedName ?? clock.displayName)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    if isNearest {
                        Text("Nearest")
                            .font(.caption.bold())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor, in: Capsule())
                    }
                }
                Text(savedName == nil
                     ? [clock.model, clock.mac].compactMap { $0 }.joined(separator: " · ")
                     : "Already added")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Image(systemName: "cellularbars", variableValue: clock.signalStrength)
                    .foregroundStyle(Color.primary)
                Text("\(clock.rssi) dBm")
                    .font(.caption2)
                    .foregroundStyle(Color.secondary)
                    .monospacedDigit()
            }
        }
    }
}
