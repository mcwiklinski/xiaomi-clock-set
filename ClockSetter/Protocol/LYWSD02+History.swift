import Foundation

/// The clock's stored history: one record per completed hour.
///
/// Download (from headdirt/lywsd and drslid/LYWSD02_BLE_Dashboard): read `historyCounts`,
/// subscribe to `history`, write the start index to `historyIndex`, collect the notifications.
/// Confirmed on the tested clocks (2026-12-05): temperatures are tenths of a °C (unlike the live
/// reading, which is hundredths), and the highest value of the hour comes before the lowest.
extension LYWSD02 {

    struct HistoryCounts: Equatable, Sendable {
        /// Index of the newest hourly record.
        var newestIndex: UInt32
        /// How many records the clock keeps; the oldest is `newestIndex - keptCount + 1`.
        var keptCount: UInt32

        var oldestIndex: UInt32 {
            guard keptCount > 0 else { return newestIndex }
            return newestIndex >= keptCount - 1 ? newestIndex - (keptCount - 1) : 0
        }

        /// Start index for the newest `count` records (all of them if `count` is larger).
        func startIndex(forLast count: Int) -> UInt32 {
            guard keptCount > 0, count > 0 else { return newestIndex }
            let wanted = min(Int64(count), Int64(keptCount))
            let first = Int64(newestIndex) - wanted + 1   // signed: can't underflow
            return UInt32(max(Int64(oldestIndex), first))
        }

        /// Records from `start` up to and including the newest.
        func recordCount(from start: UInt32) -> Int {
            guard keptCount > 0, start <= newestIndex else { return 0 }
            return Int(newestIndex - start) + 1
        }
    }

    static func decodeHistoryCounts(_ data: Data) throws -> HistoryCounts {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else {
            throw DecodingError.unexpectedLength(field: "history counts", actual: bytes.count)
        }
        return HistoryCounts(newestIndex: bytes.uint32LE(at: 0), keptCount: bytes.uint32LE(at: 4))
    }

    static func encodeHistoryIndex(_ index: UInt32) -> Data {
        Data(index.littleEndianBytes)
    }

    /// One hour: `<UInt32 index><UInt32 unix time><Int16 max temp><UInt8 max RH><Int16 min temp><UInt8 min RH>`.
    struct HistoryRecord: Equatable, Sendable, Identifiable {
        var index: UInt32
        /// Start of the hour, in the clock's own Unix time.
        var timestamp: UInt32
        var maxTemperatureRaw: Int16
        var maxHumidity: Int
        var minTemperatureRaw: Int16
        var minHumidity: Int
        /// The 14 bytes as received, for the CSV export.
        var raw: Data

        var id: UInt32 { index }
        var date: Date { Date(timeIntervalSince1970: TimeInterval(timestamp)) }

        /// Tenths of a °C: raw 242 = 24.2 °C (checked against the clock's display).
        static let temperatureScale = 10.0
        var maxTemperature: Double { Double(maxTemperatureRaw) / Self.temperatureScale }
        var minTemperature: Double { Double(minTemperatureRaw) / Self.temperatureScale }
    }

    static func decodeHistoryRecord(_ data: Data) throws -> HistoryRecord {
        let bytes = [UInt8](data)
        guard bytes.count >= 14 else {
            throw DecodingError.unexpectedLength(field: "history record", actual: bytes.count)
        }
        return HistoryRecord(
            index: bytes.uint32LE(at: 0),
            timestamp: bytes.uint32LE(at: 4),
            maxTemperatureRaw: bytes.int16LE(at: 8),
            maxHumidity: Int(bytes[10]),
            minTemperatureRaw: bytes.int16LE(at: 11),
            minHumidity: Int(bytes[13]),
            raw: Data(bytes.prefix(14))
        )
    }
}
