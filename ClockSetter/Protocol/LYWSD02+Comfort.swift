import Foundation

extension LYWSD02.UUIDs {
    /// Read. 6 bytes: Int16 high temp ×100, Int16 low temp ×100 (LE), UInt8 high RH, UInt8 low RH.
    /// The characteristic accepts writes, but the tested clocks keep the old values (2026-12-05).
    static let comfort = "EBE0CCD7-7A0A-4B0C-8A1A-6FF2997DA3A6"
}

/// The temperature and humidity range the clock treats as comfortable.
///
/// From headdirt/lywsd (`struct.pack("<hhBB", max×100, min×100, hum_max, hum_min)`, "firmware
/// stores the high endpoint first"). Always in °C. Not documented by Xiaomi. Read only in this app.
extension LYWSD02 {

    struct ComfortRange: Equatable, Sendable {
        var temperatureLow: Double
        var temperatureHigh: Double
        var humidityLow: Int
        var humidityHigh: Int
    }

    static func decodeComfort(_ data: Data) throws -> ComfortRange {
        let bytes = [UInt8](data)
        guard bytes.count >= 6 else {
            throw DecodingError.unexpectedLength(field: "comfort range", actual: bytes.count)
        }
        return ComfortRange(
            temperatureLow: Double(bytes.int16LE(at: 2)) / 100,
            temperatureHigh: Double(bytes.int16LE(at: 0)) / 100,
            humidityLow: Int(bytes[5]),
            humidityHigh: Int(bytes[4])
        )
    }
}
