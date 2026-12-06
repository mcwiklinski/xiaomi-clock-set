import SwiftUI

/// Home screen: saved clocks and the Sync all button.
struct ClockListView: View {
    @Environment(BluetoothService.self) private var bluetooth
    @Environment(ClockStore.self) private var store
    @Environment(ClockSyncer.self) private var syncer
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var isAdding = DebugOptions.openAddClock
    #else
    @State private var isAdding = false
    #endif

    var body: some View {
        List {
            if let problem = bluetooth.problem {
                Section {
                    BluetoothProblemView(problem: problem, state: bluetooth.state)
                }
            }

            if !store.clocks.isEmpty {
                Section {
                    ForEach(store.clocks) { clock in
                        NavigationLink(value: clock.id) {
                            SavedClockRow(clock: clock, status: syncer.statuses[clock.id])
                        }
                        .disabled(syncer.isSyncing)
                    }
                    .onDelete { store.remove(atOffsets: $0) }
                    .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Tap a clock for details. Swipe left to remove it.")
                }
            }
        }
        .overlay {
            if store.clocks.isEmpty {
                ContentUnavailableView {
                    Label("No clocks yet", systemImage: "clock")
                } description: {
                    Text("Add your clocks once. After that, one tap sets them all to this phone's time.")
                } actions: {
                    Button("Add clock") { isAdding = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !store.clocks.isEmpty {
                SyncAllButton()
            }
        }
        .navigationTitle("Clocks")
        .navigationDestination(for: UUID.self) { id in
            ClockDetailView(clockID: id)
        }
        .toolbar {
            if !store.clocks.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAdding = true
                } label: {
                    Label("Add clock", systemImage: "plus")
                }
                .disabled(syncer.isSyncing)
            }
        }
        .sheet(isPresented: $isAdding) {
            AddClockView()
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the app later: show "Last synced …" again instead of old results.
            if phase == .background { syncer.clearStatuses() }
        }
    }
}

private struct SyncAllButton: View {
    @Environment(BluetoothService.self) private var bluetooth
    @Environment(ClockSyncer.self) private var syncer

    var body: some View {
        Button {
            Task { await syncer.syncAll() }
        } label: {
            HStack(spacing: 8) {
                if syncer.isSyncing {
                    ProgressView()
                    Text("Syncing…")
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("Sync all")
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(syncer.isSyncing || !bluetooth.isAvailable)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private struct SavedClockRow: View {
    let clock: SavedClock
    let status: ClockSyncer.Status?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(clock.name)
                    .font(.headline)
                Spacer()
                if let address = clock.shortAddress {
                    Text(address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            statusLine
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .waiting:
            Label("Waiting…", systemImage: "hourglass")
                .foregroundStyle(.secondary)
        case .syncing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Syncing…")
            }
            .foregroundStyle(.secondary)
        case .done(let result):
            Label(ClockFormatting.syncSummary(result), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        case nil:
            if let last = clock.lastSync {
                Text("Last synced \(ClockFormatting.when(last.date))")
                    .foregroundStyle(.secondary)
            } else {
                Text("Not synced yet")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
