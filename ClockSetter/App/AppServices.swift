import Foundation

/// The app's single Bluetooth service, clock list and syncer, shared by the screens and the
/// Shortcuts action (which runs in the same app process).
@MainActor
final class AppServices {
    static let shared = AppServices()

    let bluetooth: BluetoothService
    let store: ClockStore
    let syncer: ClockSyncer

    private init() {
        bluetooth = BluetoothService()
        store = ClockStore()
        syncer = ClockSyncer(bluetooth: bluetooth, store: store)
    }
}
