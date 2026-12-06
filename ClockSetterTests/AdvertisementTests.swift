import Foundation
import Testing
@testable import ClockSetter

private func hex(_ string: String) -> Data {
    let clean = string.replacingOccurrences(of: " ", with: "")
    var bytes: [UInt8] = []
    var index = clean.startIndex
    while index < clean.endIndex {
        let next = clean.index(index, offsetBy: 2)
        bytes.append(UInt8(clean[index..<next], radix: 16)!)
        index = next
    }
    return Data(bytes)
}

/// Bytes read with nRF Connect from two LYWSD02MMC clocks on 2026-12-05, with the MAC addresses
/// in the manufacturer data replaced by made-up ones (A4:C1:38:11:22:33 and A4:C1:38:44:55:66).
/// Manufacturer data includes the company ID (8F03) first, as iOS delivers it.
private enum Clock1 {
    static let serviceData = hex("4858 4225 D9 B05176FB5044C93190051599821A")
    static let manufacturerData = hex("8F03 1058 4225 D7 33221138C1A4")
}

private enum Clock2 {
    static let serviceData = hex("4858 4225 E9 16AC6D9D0BA61B6B9205B42D37FE")
    static let manufacturerData = hex("8F03 1058 4225 E9 66554438C1A4")
    static let timeRead = hex("696A146B010000")
}

@Suite("Advertisement")
struct AdvertisementTests {

    @Test func serviceDataHasProductIDButNoMAC() throws {
        let beacon = try #require(LYWSD02.parseMiBeacon(Clock1.serviceData))
        #expect(beacon.frameControl == 0x5848)
        #expect(beacon.productID == 0x2542)
        #expect(beacon.counter == 0xD9)
        #expect(beacon.mac == nil)
    }

    @Test func manufacturerDataHasProductIDAndMAC() throws {
        let beacon = try #require(LYWSD02.parseManufacturerData(Clock1.manufacturerData))
        #expect(beacon.productID == 0x2542)
        #expect(beacon.mac == "A4:C1:38:11:22:33")
    }

    @Test func bothClocksAreRecognisedAndTellApart() throws {
        let one = try #require(LYWSD02.identifyClock(
            name: nil, serviceData: Clock1.serviceData, manufacturerData: Clock1.manufacturerData))
        let two = try #require(LYWSD02.identifyClock(
            name: nil, serviceData: Clock2.serviceData, manufacturerData: Clock2.manufacturerData))
        #expect(one == .init(model: "LYWSD02MMC", mac: "A4:C1:38:11:22:33"))
        #expect(two == .init(model: "LYWSD02MMC", mac: "A4:C1:38:44:55:66"))
    }

    @Test func eitherFrameAloneIsEnough() {
        #expect(LYWSD02.identifyClock(name: nil, serviceData: Clock1.serviceData, manufacturerData: nil)
                == .init(model: "LYWSD02MMC", mac: nil))
        #expect(LYWSD02.identifyClock(name: nil, serviceData: nil, manufacturerData: Clock2.manufacturerData)
                == .init(model: "LYWSD02MMC", mac: "A4:C1:38:44:55:66"))
    }

    @Test func nameAloneIsEnough() {
        #expect(LYWSD02.identifyClock(name: "LYWSD02MMC", serviceData: nil, manufacturerData: nil)
                == .init(model: nil, mac: nil))
    }

    @Test func otherXiaomiProductIsIgnored() {
        // Same frame, product ID 0x055B (LYWSD03MMC thermometer).
        #expect(LYWSD02.identifyClock(name: nil, serviceData: hex("4858 5B05 D9 B05176"), manufacturerData: nil) == nil)
    }

    @Test func otherCompanyIsIgnored() {
        #expect(LYWSD02.parseManufacturerData(hex("4C00 1058 4225 D7 33221138C1A4")) == nil)
        #expect(LYWSD02.identifyClock(name: nil, serviceData: nil, manufacturerData: hex("4C00 0215")) == nil)
    }

    @Test func nothingAtAll() {
        #expect(LYWSD02.identifyClock(name: nil, serviceData: nil, manufacturerData: nil) == nil)
        #expect(LYWSD02.parseMiBeacon(hex("4858")) == nil)
    }
}

@Suite("Display")
struct DisplayTests {

    @Test func secondClockTimeOfDay() throws {
        #expect(try LYWSD02.decodeTime(Clock2.timeRead).displayedTimeOfDay == "20:47:53")
    }

    @Test func timeOfDayWrapsAtMidnight() {
        let time = LYWSD02.ClockTime(timestamp: 1_796_515_200 - 1, utcOffsetHours: 0)  // 23:59:59 UTC
        #expect(time.displayedTimeOfDay == "23:59:59")
        #expect(LYWSD02.ClockTime(timestamp: 1_796_515_200 - 1, utcOffsetHours: 1).displayedTimeOfDay == "00:59:59")
    }

    @Test(arguments: [
        (0.0, "In sync"),
        (1.4, "In sync"),
        (-1.2, "In sync"),
        (45, "45 s fast"),
        (120, "2 min fast"),
        (-192, "3 min 12 s slow"),
        (3600, "1 h fast"),
        (3725, "1 h 2 min fast"),
        (-7200, "2 h slow"),
    ])
    func drift(seconds: Double, expected: String) {
        #expect(ClockFormatting.drift(seconds) == expected)
    }
}
