import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            #if DEBUG
            if DebugOptions.openHistory {
                HistoryView(clockID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
            } else {
                ClockListView()
            }
            #else
            ClockListView()
            #endif
        }
    }
}

#Preview {
    let bluetooth = BluetoothService()
    let store = ClockStore(defaults: UserDefaults(suiteName: "preview")!)
    ContentView()
        .environment(bluetooth)
        .environment(store)
        .environment(ClockSyncer(bluetooth: bluetooth, store: store))
}
