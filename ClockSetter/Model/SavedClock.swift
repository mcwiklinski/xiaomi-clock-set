import Foundation

/// The outcome of one successful sync, kept so the list can show "Last synced …".
struct SyncResult: Codable, Equatable, Sendable {
    var date: Date
    /// How far off the clock was before syncing. Positive: fast. Negative: slow.
    var driftBefore: TimeInterval
    var battery: Int?
}

/// A clock the user added and named.
struct SavedClock: Codable, Identifiable, Equatable, Sendable {
    /// `CBPeripheral.identifier`: stable on this phone. iOS never exposes the MAC, so this is the key.
    let id: UUID
    var name: String
    /// From the advertisement, for display only.
    var mac: String?
    var lastSync: SyncResult?

    /// "…22:33"
    var shortAddress: String? {
        mac.map(LYWSD02.shortAddress)
    }
}
