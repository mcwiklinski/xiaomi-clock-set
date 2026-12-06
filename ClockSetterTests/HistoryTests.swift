import Foundation
import Testing
@testable import ClockSetter

@Suite("History")
struct HistoryTests {

    @Test func realCountsFromBothClocks() throws {
        // nRF Connect reads of EBE0CCB9 on 2026-12-05.
        let one = try LYWSD02.decodeHistoryCounts(Data([0x2A, 0x7D, 0x00, 0x00, 0x2B, 0x0E, 0x00, 0x00]))
        let two = try LYWSD02.decodeHistoryCounts(Data([0x55, 0x7D, 0x00, 0x00, 0x56, 0x0E, 0x00, 0x00]))
        #expect(one == .init(newestIndex: 32042, keptCount: 3627))
        #expect(two == .init(newestIndex: 32085, keptCount: 3670))
        // Both start at the same record number: consistent with "every hour since the batteries went in".
        #expect(one.oldestIndex == 28416)
        #expect(two.oldestIndex == 28416)
    }

    @Test func startIndexForASpan() {
        let counts = LYWSD02.HistoryCounts(newestIndex: 32042, keptCount: 3627)
        #expect(counts.startIndex(forLast: 24) == 32019)
        #expect(counts.recordCount(from: 32019) == 24)
        #expect(counts.startIndex(forLast: 1) == 32042)
        #expect(counts.startIndex(forLast: .max) == 28416)          // "All" is capped at what's kept
        #expect(counts.recordCount(from: 28416) == 3627)
        #expect(counts.recordCount(from: 40000) == 0)
    }

    @Test func emptyAndOddCounts() {
        let empty = LYWSD02.HistoryCounts(newestIndex: 0, keptCount: 0)
        #expect(empty.recordCount(from: empty.startIndex(forLast: 24)) == 0)
        let odd = LYWSD02.HistoryCounts(newestIndex: 5, keptCount: 100)   // more kept than numbered
        #expect(odd.oldestIndex == 0)
        #expect(odd.startIndex(forLast: 1000) == 0)
    }

    @Test func tooShortCountsThrow() {
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeHistoryCounts(Data([0, 0, 0, 0])) }
    }

    @Test func realRecordFromTheClock() throws {
        // Newest record of clock 2, read on 2026-12-05 at 21:56 (shown as "2.4 – 2.4 °C" before the fix).
        let bytes: [UInt8] = [0x56, 0x7D, 0x00, 0x00, 0x40, 0x6D, 0x14, 0x6B,
                              0xF2, 0x00, 0x27, 0xED, 0x00, 0x24]
        let record = try LYWSD02.decodeHistoryRecord(Data(bytes))
        #expect(record.index == 32086)
        #expect(record.timestamp == 1_796_500_800)                // 5 Dec 20:00 UTC = 21:00 in Berlin
        #expect(record.maxTemperatureRaw == 242)
        #expect(record.maxTemperature == 24.2)
        #expect(record.maxHumidity == 39)
        #expect(record.minTemperature == 23.7)
        #expect(record.minHumidity == 36)
        #expect(record.raw.hexString == "567D0000406D146BF20027ED0024")
    }

    @Test func negativeTemperatureRecord() throws {
        let bytes = [UInt8](repeating: 0, count: 8) + [0xCC, 0xFF, 90, 0xC4, 0xFF, 80]   // −5.2 / −6.0
        let record = try LYWSD02.decodeHistoryRecord(Data(bytes))
        #expect(record.maxTemperature == -5.2)
        #expect(record.minTemperature == -6.0)
    }

    @Test func shortRecordThrows() {
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeHistoryRecord(Data(count: 13)) }
    }

    @Test func indexEncoding() {
        #expect(LYWSD02.encodeHistoryIndex(32019) == Data([0x13, 0x7D, 0x00, 0x00]))
    }

    @Test func dateTexts() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let date = Date(timeIntervalSince1970: 1_796_497_200)   // 19:00 UTC = 20:00 in Berlin
        #expect(ClockFormatting.dayAndTime(date, calendar: calendar) == "5 Dec 20:00")
        #expect(ClockFormatting.isoMinute(date, calendar: calendar) == "2026-12-05 20:00")
    }
}
