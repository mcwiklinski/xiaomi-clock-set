#if DEBUG
import Foundation

/// Launch arguments for checking screens in the simulator, which has no Bluetooth.
/// Example: `xcrun simctl launch booted <APP_BUNDLE_ID> -demoClocks -openAddClock`
enum DebugOptions {
    /// The Add clock list shows sample clocks instead of scanning.
    static let demoClocks = ProcessInfo.processInfo.arguments.contains("-demoClocks")
    /// The Add clock sheet opens on launch.
    static let openAddClock = ProcessInfo.processInfo.arguments.contains("-openAddClock")
    /// Opens the History screen of the demo clock 1111… on launch (with -demoClocks: made-up data).
    static let openHistory = ProcessInfo.processInfo.arguments.contains("-openHistory")

    /// A made-up history (warm, humid peaks twice a day) to check the History screen.
    static func demoHistory(hours: Int) -> (counts: LYWSD02.HistoryCounts, records: [LYWSD02.HistoryRecord]) {
        let counts = LYWSD02.HistoryCounts(newestIndex: 32042, keptCount: 3627)
        let start = counts.startIndex(forLast: hours)
        let lastHour = (UInt32(Date().timeIntervalSince1970) / 3600 - 1) * 3600
        var records: [LYWSD02.HistoryRecord] = []
        for index in start...counts.newestIndex {
            let timestamp = lastHour - (counts.newestIndex - index) * 3600
            let hourOfDay = Int(timestamp / 3600 % 24) + 1
            let shower = hourOfDay == 7 || hourOfDay == 21
            let base = 21.0 + 1.2 * sin(Double(hourOfDay) / 24 * 2 * .pi)
            let minT = Int16((base * 10).rounded()), maxT = Int16(((base + (shower ? 2.5 : 0.4)) * 10).rounded())
            let minH = 45 + hourOfDay % 5, maxH = shower ? 85 : minH + 3
            var bytes = index.littleEndianBytes + timestamp.littleEndianBytes
            bytes += [UInt8(truncatingIfNeeded: maxT), UInt8(truncatingIfNeeded: maxT >> 8), UInt8(maxH)]
            bytes += [UInt8(truncatingIfNeeded: minT), UInt8(truncatingIfNeeded: minT >> 8), UInt8(minH)]
            if let record = try? LYWSD02.decodeHistoryRecord(Data(bytes)) { records.append(record) }
        }
        return (counts, records)
    }
}

extension BluetoothService {
    /// Two clocks plus a weaker third one. IDs 1111… and 2222… can be pre-saved in
    /// the simulator's `savedClocks` to show the "Already added" row.
    static let demoClocks: [DiscoveredClock] = [
        DiscoveredClock(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
                        model: "LYWSD02MMC", mac: "A4:C1:38:11:22:33", rssi: -38, lastSeen: .now),
        DiscoveredClock(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
                        model: "LYWSD02MMC", mac: "A4:C1:38:44:55:66", rssi: -71, lastSeen: .now),
        DiscoveredClock(id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
                        model: "LYWSD02MMC", mac: "A4:C1:38:12:34:56", rssi: -88, lastSeen: .now),
    ]
}
#endif
