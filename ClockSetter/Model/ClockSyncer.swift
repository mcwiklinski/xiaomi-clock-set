import Foundation
import Observation

/// Runs "Sync all": each saved clock in turn, one at a time.
@MainActor
@Observable
final class ClockSyncer {
    enum Status: Equatable {
        case waiting
        case syncing
        case done(SyncResult)
        case failed(String)
    }

    /// Status of the current or last Sync all, per clock. Empty until the first sync.
    private(set) var statuses: [UUID: Status] = [:]
    private(set) var isSyncing = false

    @ObservationIgnored private let bluetooth: BluetoothService
    @ObservationIgnored private let store: ClockStore

    init(bluetooth: BluetoothService, store: ClockStore) {
        self.bluetooth = bluetooth
        self.store = store
    }

    func syncAll() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let ids = store.clocks.map(\.id)
        statuses = Dictionary(uniqueKeysWithValues: ids.map { ($0, .waiting) })

        await bluetooth.waitUntilReady()
        if let problem = bluetooth.problem {
            statuses = Dictionary(uniqueKeysWithValues: ids.map { ($0, .failed(problem)) })
            return
        }
        // One after another: more reliable than parallel, and only a few seconds per clock.
        for id in ids {
            await sync(id)
        }
    }

    /// One-paragraph result of the last Sync all, for the Shortcuts action.
    var summary: String {
        Self.summary(clocks: store.clocks, statuses: statuses)
    }

    /// "Both clocks synced." / "Kitchen synced. Bedroom: Couldn't reach…"
    nonisolated static func summary(clocks: [SavedClock], statuses: [UUID: Status]) -> String {
        guard !clocks.isEmpty else { return "No clocks saved yet. Add them in Xiaomi Clock Set first." }
        var synced: [String] = []
        var problems: [String] = []
        for clock in clocks {
            switch statuses[clock.id] {
            case .done: synced.append(clock.name)
            case .failed(let message): problems.append("\(clock.name): \(message)")
            default: problems.append("\(clock.name): not synced.")
            }
        }
        if problems.isEmpty {
            switch synced.count {
            case 1: return "\(synced[0]) synced."
            case 2: return "Both clocks synced."
            default: return "All \(synced.count) clocks synced."
            }
        }
        var lines: [String] = []
        if !synced.isEmpty {
            lines.append(synced.joined(separator: ", ") + " synced.")
        }
        lines.append(contentsOf: problems)
        return lines.joined(separator: "\n")
    }

    /// Forgets the statuses, e.g. when the list is opened again later.
    func clearStatuses() {
        guard !isSyncing else { return }
        statuses = [:]
    }

    private func sync(_ id: UUID) async {
        statuses[id] = .syncing
        do {
            let result: SyncResult
            do {
                result = try await syncOnce(id)
            } catch let error as ClockError where error.isRetryable {
                try? await Task.sleep(for: .seconds(1))
                result = try await syncOnce(id)
            }
            store.recordSync(id, result)
            statuses[id] = .done(result)
        } catch {
            statuses[id] = .failed(error.localizedDescription)
        }
    }

    private func syncOnce(_ id: UUID) async throws -> SyncResult {
        defer { bluetooth.disconnect(from: id) }
        let connection = try await bluetooth.connect(to: id)
        try await connection.prepare()
        return try await connection.syncTime().result
    }
}
