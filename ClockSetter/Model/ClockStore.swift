import Foundation
import Observation

/// The user's saved clocks, kept as JSON in UserDefaults.
@MainActor
@Observable
final class ClockStore {
    private(set) var clocks: [SavedClock] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key = "savedClocks"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([SavedClock].self, from: data) {
            clocks = saved
        }
    }

    func clock(_ id: UUID) -> SavedClock? {
        clocks.first { $0.id == id }
    }

    func contains(_ id: UUID) -> Bool {
        clock(id) != nil
    }

    /// Adds a clock. An empty name becomes "Clock …22:33" (or "Clock 2" without a MAC).
    func add(id: UUID, name: String, mac: String?) {
        guard !contains(id) else { return }
        let fallback = mac.map { "Clock " + LYWSD02.shortAddress($0) } ?? "Clock \(clocks.count + 1)"
        clocks.append(SavedClock(id: id, name: Self.clean(name) ?? fallback, mac: mac))
        save()
    }

    /// Renames a clock. An empty name is ignored.
    func rename(_ id: UUID, to name: String) {
        guard let index = clocks.firstIndex(where: { $0.id == id }), let name = Self.clean(name) else { return }
        clocks[index].name = name
        save()
    }

    func remove(_ id: UUID) {
        clocks.removeAll { $0.id == id }
        save()
    }

    func remove(atOffsets offsets: IndexSet) {
        clocks.remove(atOffsets: offsets)
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        clocks.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func recordSync(_ id: UUID, _ result: SyncResult) {
        guard let index = clocks.firstIndex(where: { $0.id == id }) else { return }
        clocks[index].lastSync = result
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(clocks) {
            defaults.set(data, forKey: key)
        }
    }

    private static func clean(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
