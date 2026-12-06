import AppIntents

/// "Sync clocks" for Shortcuts and Siri: runs Sync all and says how it went.
///
/// Runs in the foreground: the app opens, so Bluetooth works without background permissions.
struct SyncClocksIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync clocks"
    static let description = IntentDescription("Sets all your saved clocks to this iPhone's time.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let services = AppServices.shared
        if !services.store.clocks.isEmpty {
            await services.syncer.syncAll()
        }
        return .result(dialog: IntentDialog(stringLiteral: services.syncer.summary))
    }
}

/// Makes the action available in Shortcuts and to Siri without any setup.
struct ClockSetterShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncClocksIntent(),
            phrases: [
                "Sync clocks in \(.applicationName)",
                "Sync my clocks with \(.applicationName)",
                "Set the clocks with \(.applicationName)",
            ],
            shortTitle: "Sync clocks",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
