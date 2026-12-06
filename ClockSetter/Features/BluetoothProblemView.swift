import CoreBluetooth
import SwiftUI

/// Bluetooth off / not allowed, with a Settings link when it helps.
struct BluetoothProblemView: View {
    let problem: String
    let state: CBManagerState

    var body: some View {
        Label(problem, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
        if state == .unauthorized, let url = URL(string: UIApplication.openSettingsURLString) {
            Link("Open Settings", destination: url)
        }
    }
}
