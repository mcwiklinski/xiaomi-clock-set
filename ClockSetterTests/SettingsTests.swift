import Foundation
import Testing
@testable import ClockSetter

@Suite("12/24-hour format")
struct TimeFormatTests {
    let now = Date(timeIntervalSince1970: 1_796_499_325)   // 5 Dec 2026, 19:35:25 UTC
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    @Test func twelveHourRead() throws {
        let time = try LYWSD02.decodeTime(Data([0x7D, 0x67, 0x14, 0x6B, 0x01, 0x00, 0xAA]))
        #expect(time.timeFormat == .twelveHour)
        #expect(time.reserved == 0)
    }

    @Test func fiveByteClockHasNoFormat() throws {
        #expect(try LYWSD02.decodeTime(Data([0x7D, 0x67, 0x14, 0x6B, 0x01])).timeFormat == nil)
    }

    @Test func timeWriteIsFiveBytes() {
        // The clock only applies the time from the 5-byte form.
        #expect(LYWSD02.encodeTime(LYWSD02.clockTime(for: now, in: berlin)).hexString == "7D67146B01")
    }

    @Test func formatWriteIsSevenBytes() {
        var time = LYWSD02.clockTime(for: now, in: berlin)
        time.reserved = 0x05
        time.formatByte = LYWSD02.TimeFormat.twelveHour.byte
        #expect(LYWSD02.encodeTime(time).hexString == "7D67146B0105AA")   // unknown byte kept, 12-hour
    }

    @Test func formatBytes() {
        #expect(LYWSD02.TimeFormat.twelveHour.byte == 0xAA)
        #expect(LYWSD02.TimeFormat.twentyFourHour.byte == 0x00)
        #expect(LYWSD02.TimeFormat(byte: 0xAA) == .twelveHour)
        #expect(LYWSD02.TimeFormat(byte: 0x00) == .twentyFourHour)
    }
}

@Suite("Comfort range")
struct ComfortTests {

    @Test func decodeHighFirst() throws {
        // Read from the second clock on 2026-12-05: 8C0A6C075514 = 27.00 °C, 19.00 °C, 85 %, 20 %.
        let range = try LYWSD02.decodeComfort(Data([0x8C, 0x0A, 0x6C, 0x07, 85, 20]))
        #expect(range == .init(temperatureLow: 19, temperatureHigh: 27, humidityLow: 20, humidityHigh: 85))
    }

    @Test func tooShortThrows() {
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeComfort(Data([1, 2, 3])) }
    }
}
