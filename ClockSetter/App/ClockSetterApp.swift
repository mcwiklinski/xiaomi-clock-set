import SwiftUI

@main
struct ClockSetterApp: App {
    private let services = AppServices.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(services.bluetooth)
                .environment(services.store)
                .environment(services.syncer)
        }
    }
}
