import Foundation
import Testing
@testable import ClockSetter

@Suite("Temperature")
struct TemperatureTests {

    @Test func celsiusAndFahrenheit() {
        #expect(ClockFormatting.temperature(21.46, in: .celsius) == "21.5 °C")
        #expect(ClockFormatting.temperature(23.45, in: .fahrenheit) == "74.2 °F")   // 74.21
        #expect(ClockFormatting.temperature(-5.26, in: .celsius) == "-5.3 °C")
        #expect(ClockFormatting.temperature(0, in: .fahrenheit) == "32.0 °F")
    }

    @Test func realSensorBytesShownInBothUnits() throws {
        let reading = try LYWSD02.decodeSensorData(Data([0x29, 0x09, 0x37]))   // 23.45 °C, 55 %
        #expect(ClockFormatting.temperature(reading.temperatureCelsius, in: .fahrenheit) == "74.2 °F")
        #expect(reading.humidityPercent == 55)
    }
}

@Suite("Shortcuts summary")
struct SyncSummaryTests {
    let first = SavedClock(id: UUID(), name: "Kitchen", mac: nil)
    let second = SavedClock(id: UUID(), name: "Bedroom", mac: nil)
    let done = ClockSyncer.Status.done(SyncResult(date: .now, driftBefore: 0, battery: nil))

    @Test func allSynced() {
        #expect(ClockSyncer.summary(clocks: [first, second],
                                    statuses: [first.id: done, second.id: done]) == "Both clocks synced.")
        #expect(ClockSyncer.summary(clocks: [first], statuses: [first.id: done]) == "Kitchen synced.")
    }

    @Test func oneFailed() {
        let summary = ClockSyncer.summary(
            clocks: [first, second],
            statuses: [first.id: done, second.id: .failed("Couldn't reach the clock.")]
        )
        #expect(summary == "Kitchen synced.\nBedroom: Couldn't reach the clock.")
    }

    @Test func noClocks() {
        #expect(ClockSyncer.summary(clocks: [], statuses: [:]) == "No clocks saved yet. Add them in Xiaomi Clock Set first.")
    }
}
