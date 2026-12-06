import Foundation
import Testing
@testable import ClockSetter

/// 2026-12-05 11:34:00 UTC = Unix 1796470440 = A8 F6 13 6B (little-endian).
private let winterDate = Date(timeIntervalSince1970: 1_796_470_440)
/// 2026-07-01 10:00:00 UTC = Unix 1782900000 = 20 E5 44 6A (little-endian).
private let summerDate = Date(timeIntervalSince1970: 1_782_900_000)

private func zone(_ identifier: String) -> TimeZone {
    TimeZone(identifier: identifier)!
}

private func hex(_ string: String) -> Data {
    var bytes: [UInt8] = []
    var index = string.startIndex
    while index < string.endIndex {
        let next = string.index(index, offsetBy: 2)
        bytes.append(UInt8(string[index..<next], radix: 16)!)
        index = next
    }
    return Data(bytes)
}

@Suite("Time encoding")
struct TimeEncodingTests {

    @Test func utc() {
        #expect(LYWSD02.timePayload(for: winterDate, in: zone("UTC")).hexString == "A8F6136B00")
    }

    @Test func centralEuropeWinterMatchesManualTestValue() {
        // Same bytes as the hand-made nRF Connect test value for 12:34 CET.
        #expect(LYWSD02.timePayload(for: winterDate, in: zone("Europe/Ljubljana")).hexString == "A8F6136B01")
    }

    @Test func centralEuropeSummerUsesDaylightSaving() {
        #expect(LYWSD02.timePayload(for: summerDate, in: zone("Europe/Ljubljana")).hexString == "20E5446A02")
    }

    @Test func negativeWholeHourOffset() {
        // −5 as Int8 is 0xFB.
        #expect(LYWSD02.timePayload(for: winterDate, in: zone("America/New_York")).hexString == "A8F6136BFB")
    }

    @Test func halfHourZoneMovesTheRestIntoTheTimestamp() {
        let time = LYWSD02.clockTime(for: winterDate, in: zone("Asia/Kolkata"))   // UTC+5:30
        #expect(time.utcOffsetHours == 5)
        #expect(time.timestamp == 1_796_470_440 + 1800)
    }

    @Test func quarterHourZone() {
        let time = LYWSD02.clockTime(for: winterDate, in: zone("Asia/Kathmandu"))  // UTC+5:45
        #expect(time.utcOffsetHours == 5)
        #expect(time.timestamp == 1_796_470_440 + 2700)
    }

    @Test func negativeHalfHourZone() {
        let time = LYWSD02.clockTime(for: winterDate, in: zone("America/St_Johns")) // UTC−3:30
        #expect(time.utcOffsetHours == -3)
        #expect(time.timestamp == 1_796_470_440 - 1800)
    }

    @Test func fractionalSecondsAreDropped() {
        let date = winterDate.addingTimeInterval(0.9)
        #expect(LYWSD02.clockTime(for: date, in: zone("UTC")).timestamp == 1_796_470_440)
    }

    @Test("Display shows local wall-clock time", arguments: [
        "UTC", "Europe/Ljubljana", "America/New_York", "America/Los_Angeles",
        "Asia/Kolkata", "Asia/Kathmandu", "America/St_Johns", "Pacific/Kiritimati",
        "Pacific/Pago_Pago", "Australia/Adelaide",
    ])
    func displayMatchesLocalTime(identifier: String) {
        for date in [winterDate, summerDate] {
            let timeZone = zone(identifier)
            let time = LYWSD02.clockTime(for: date, in: timeZone)
            let expected = Int64(date.timeIntervalSince1970) + Int64(timeZone.secondsFromGMT(for: date))
            #expect(time.displayedSeconds == expected)
            #expect(LYWSD02.drift(of: time, comparedTo: date, in: timeZone) == 0)
        }
    }
}

@Suite("Time decoding and drift")
struct TimeDecodingTests {

    @Test func realLYWSD02MMCRead() throws {
        // Read from a test clock with nRF Connect on 2026-12-05 at 20:35 (UTC+1).
        let time = try LYWSD02.decodeTime(hex("7D67146B010000"))
        #expect(time == LYWSD02.ClockTime(timestamp: 1_796_499_325, utcOffsetHours: 1, reserved: 0, formatByte: 0))
        #expect(time.timeFormat == .twentyFourHour)

        let phoneTime = Date(timeIntervalSince1970: 1_796_499_325)  // 19:35:25 UTC
        #expect(LYWSD02.drift(of: time, comparedTo: phoneTime, in: zone("Europe/Berlin")) == 0)
    }

    @Test func fiveBytes() throws {
        let time = try LYWSD02.decodeTime(hex("A8F6136BFB"))
        #expect(time == LYWSD02.ClockTime(timestamp: 1_796_470_440, utcOffsetHours: -5))
    }

    @Test func fourBytesHaveNoOffset() throws {
        let time = try LYWSD02.decodeTime(hex("A8F6136B"))
        #expect(time == LYWSD02.ClockTime(timestamp: 1_796_470_440, utcOffsetHours: nil))
        #expect(time.displayedSeconds == 1_796_470_440)
    }

    @Test func dataSliceWithNonZeroStartIndex() throws {
        let slice = hex("00A8F6136B01").dropFirst()
        #expect(try LYWSD02.decodeTime(slice).timestamp == 1_796_470_440)
    }

    @Test(arguments: [0, 1, 3])
    func tooShortThrows(length: Int) {
        #expect(throws: LYWSD02.DecodingError.unexpectedLength(field: "time", actual: length)) {
            try LYWSD02.decodeTime(Data(repeating: 0, count: length))
        }
    }

    @Test func roundTrip() throws {
        let timeZone = zone("Europe/Ljubljana")
        let decoded = try LYWSD02.decodeTime(LYWSD02.timePayload(for: summerDate, in: timeZone))
        #expect(LYWSD02.drift(of: decoded, comparedTo: summerDate, in: timeZone) == 0)
    }

    @Test func slowClockHasNegativeDrift() {
        let timeZone = zone("Europe/Ljubljana")
        let threeMinutesAgo = winterDate.addingTimeInterval(-180)
        let time = LYWSD02.clockTime(for: threeMinutesAgo, in: timeZone)
        #expect(LYWSD02.drift(of: time, comparedTo: winterDate, in: timeZone) == -180)
    }

    @Test func clockStillOnSummerTimeIsOneHourFast() {
        // Synced in summer, never re-synced: after the change to winter time it is an hour ahead.
        let timeZone = zone("Europe/Ljubljana")
        var time = LYWSD02.clockTime(for: winterDate, in: timeZone)
        time.utcOffsetHours = 2
        #expect(LYWSD02.drift(of: time, comparedTo: winterDate, in: timeZone) == 3600)
    }
}

@Suite("Other characteristics")
struct OtherCharacteristicTests {

    @Test func clockNames() {
        #expect(LYWSD02.isClockName("LYWSD02"))
        #expect(LYWSD02.isClockName("LYWSD02MMC"))
        #expect(LYWSD02.isClockName("lywsd02mmc"))
        #expect(!LYWSD02.isClockName("LYWSD03MMC"))
        #expect(!LYWSD02.isClockName(""))
        #expect(!LYWSD02.isClockName(nil))
    }

    @Test func units() throws {
        #expect(try LYWSD02.decodeUnit(Data([0x01])) == .fahrenheit)
        #expect(try LYWSD02.decodeUnit(Data([0xFF])) == .celsius)
        #expect(try LYWSD02.decodeUnit(Data([0x00])) == .celsius)
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeUnit(Data()) }
        #expect(LYWSD02.encodeUnit(.fahrenheit) == Data([0x01]))
        #expect(LYWSD02.encodeUnit(.celsius) == Data([0xFF]))
    }

    @Test func battery() throws {
        #expect(try LYWSD02.decodeBattery(Data([87])) == 87)
        #expect(try LYWSD02.decodeBattery(Data([0xFF])) == 100)
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeBattery(Data()) }
    }

    @Test func sensorData() throws {
        #expect(try LYWSD02.decodeSensorData(hex("290937")) == .init(temperatureCelsius: 23.45, humidityPercent: 55))
        #expect(try LYWSD02.decodeSensorData(hex("F3FD5A")) == .init(temperatureCelsius: -5.25, humidityPercent: 90))
        #expect(throws: LYWSD02.DecodingError.self) { try LYWSD02.decodeSensorData(hex("2909")) }
    }
}
