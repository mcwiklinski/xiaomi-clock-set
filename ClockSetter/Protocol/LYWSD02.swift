import Foundation

/// Bluetooth LE protocol of the Xiaomi LYWSD02 / LYWSD02MMC clock.
///
/// Pure encoding and decoding only: nothing here touches CoreBluetooth, so all of it can be
/// unit-tested on the Mac. Sources: the LYWSD02-clock-sync web tool and the `h4/lywsd02`
/// Python client.
enum LYWSD02 {

    // MARK: - Discovery

    /// Advertised names look like "LYWSD02" or "LYWSD02MMC".
    static let namePrefix = "LYWSD02"

    static func isClockName(_ name: String?) -> Bool {
        guard let name else { return false }
        return name.uppercased().hasPrefix(namePrefix)
    }

    // MARK: - GATT UUIDs

    /// UUID strings, ready for `CBUUID(string:)`.
    enum UUIDs {
        static let service    = "EBE0CCB0-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Read / write. UInt32 Unix time (LE) + Int8 UTC offset in hours. Write 5 bytes;
        /// reads return 7 on the LYWSD02MMC (see `decodeTime`).
        static let time       = "EBE0CCB7-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Read / write. 1 byte: 0x01 = °F, anything else = °C.
        static let units      = "EBE0CCBE-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Read. 1 byte: battery percent.
        static let battery    = "EBE0CCC4-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Read / notify. Int16 temperature × 100 (LE) + UInt8 humidity percent.
        static let sensorData = "EBE0CCC1-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Read. 8 bytes: UInt32 newest history index + UInt32 number of records kept (LE).
        static let historyCounts = "EBE0CCB9-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Write. UInt32 (LE): index of the first history record to send.
        static let historyIndex = "EBE0CCBA-7A0A-4B0C-8A1A-6FF2997DA3A6"
        /// Notify. One 14-byte history record per notification.
        static let history = "EBE0CCBC-7A0A-4B0C-8A1A-6FF2997DA3A6"
    }

    enum DecodingError: Error, Equatable {
        case unexpectedLength(field: String, actual: Int)
    }

    // MARK: - Time

    /// 12- or 24-hour display: byte 6 of the LYWSD02MMC's 7-byte time value (headdirt/lywsd).
    enum TimeFormat: Hashable, Sendable {
        case twentyFourHour, twelveHour

        var byte: UInt8 { self == .twelveHour ? 0xAA : 0x00 }

        init(byte: UInt8) {
            self = byte == 0xAA ? .twelveHour : .twentyFourHour
        }
    }

    /// What the clock stores: a Unix timestamp plus a UTC offset in whole hours, and on the
    /// LYWSD02MMC two more bytes: one of unknown use, then the 12/24-hour format.
    /// The display shows `timestamp + utcOffsetHours × 3600`, read as UTC.
    struct ClockTime: Equatable, Sendable {
        var timestamp: UInt32
        /// `nil` when the firmware only returned 4 bytes (no offset).
        var utcOffsetHours: Int8?
        /// Byte 5 of the 7-byte form; meaning unknown, always written back unchanged.
        var reserved: UInt8? = nil
        /// Byte 6 of the 7-byte form: `0x00` 24-hour, `0xAA` 12-hour. `nil`: 5-byte form.
        var formatByte: UInt8? = nil

        var timeFormat: TimeFormat? { formatByte.map(TimeFormat.init(byte:)) }

        /// The wall-clock time on the display, as seconds since 1970 read as UTC.
        var displayedSeconds: Int64 {
            Int64(timestamp) + Int64(utcOffsetHours ?? 0) * 3600
        }

        /// "HH:mm:ss" as shown on the clock's display.
        var displayedTimeOfDay: String {
            let seconds = Int(((displayedSeconds % 86_400) + 86_400) % 86_400)
            return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
        }
    }

    /// The value that makes the clock show the local time of `date` in `timeZone`.
    ///
    /// The offset byte only holds whole hours, so the rest of the offset (e.g. the 30 min of
    /// UTC+5:30) is added to the timestamp, the same trick the web tool uses.
    static func clockTime(for date: Date, in timeZone: TimeZone) -> ClockTime {
        let offsetSeconds = timeZone.secondsFromGMT(for: date)   // includes daylight saving
        let hours = offsetSeconds / 3600                          // truncates toward zero: −3:30 → −3
        let remainder = offsetSeconds - hours * 3600              // e.g. 1800, 2700, −1800
        let unix = Int64(date.timeIntervalSince1970.rounded(.down)) + Int64(remainder)
        return ClockTime(
            timestamp: UInt32(clamping: unix),
            utcOffsetHours: Int8(clamping: hours)
        )
    }

    /// 5 bytes for the Time characteristic, or 7 when the format byte is set (LYWSD02MMC).
    static func encodeTime(_ time: ClockTime) -> Data {
        var bytes = time.timestamp.littleEndianBytes
        bytes.append(UInt8(bitPattern: time.utcOffsetHours ?? 0))
        if let formatByte = time.formatByte {
            bytes.append(time.reserved ?? 0)
            bytes.append(formatByte)
        }
        return Data(bytes)
    }

    /// Convenience: the bytes to write to set the clock to `date` in `timeZone`.
    static func timePayload(for date: Date, in timeZone: TimeZone) -> Data {
        encodeTime(clockTime(for: date, in: timeZone))
    }

    /// Decodes a read of the Time characteristic.
    ///
    /// Lengths seen: 7 bytes on the LYWSD02MMC (timestamp, offset, unknown byte, 12/24-hour
    /// format), 5 on the original LYWSD02, 4 on some older firmware (no offset).
    static func decodeTime(_ data: Data) throws -> ClockTime {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else {
            throw DecodingError.unexpectedLength(field: "time", actual: bytes.count)
        }
        return ClockTime(
            timestamp: bytes.uint32LE(at: 0),
            utcOffsetHours: bytes.count >= 5 ? Int8(bitPattern: bytes[4]) : nil,
            reserved: bytes.count >= 7 ? bytes[5] : nil,
            formatByte: bytes.count >= 7 ? bytes[6] : nil
        )
    }

    /// How far the clock's display is from local time of `date` in `timeZone`, in seconds.
    /// Positive: the clock is fast. Negative: the clock is slow.
    static func drift(of clockTime: ClockTime, comparedTo date: Date, in timeZone: TimeZone) -> TimeInterval {
        let expected = date.timeIntervalSince1970 + TimeInterval(timeZone.secondsFromGMT(for: date))
        return TimeInterval(clockTime.displayedSeconds) - expected
    }

    // MARK: - Units

    enum TemperatureUnit: Hashable, Sendable {
        case celsius, fahrenheit
    }

    static func decodeUnit(_ data: Data) throws -> TemperatureUnit {
        guard let byte = data.first else {
            throw DecodingError.unexpectedLength(field: "units", actual: 0)
        }
        return byte == 0x01 ? .fahrenheit : .celsius
    }

    /// °C is written as 0xFF, the value the clock itself reports for °C (per `h4/lywsd02`).
    /// The web tool writes 0x00 instead, which is also reported to work.
    static func encodeUnit(_ unit: TemperatureUnit) -> Data {
        Data([unit == .fahrenheit ? 0x01 : 0xFF])
    }

    // MARK: - Battery

    static func decodeBattery(_ data: Data) throws -> Int {
        guard let byte = data.first else {
            throw DecodingError.unexpectedLength(field: "battery", actual: 0)
        }
        return min(Int(byte), 100)
    }

    // MARK: - Temperature and humidity

    struct SensorReading: Equatable, Sendable {
        var temperatureCelsius: Double
        var humidityPercent: Int
    }

    static func decodeSensorData(_ data: Data) throws -> SensorReading {
        let bytes = [UInt8](data)
        guard bytes.count >= 3 else {
            throw DecodingError.unexpectedLength(field: "sensor data", actual: bytes.count)
        }
        return SensorReading(
            temperatureCelsius: Double(bytes.int16LE(at: 0)) / 100,
            humidityPercent: Int(bytes[2])
        )
    }
}

// MARK: - Byte helpers

extension UInt32 {
    var littleEndianBytes: [UInt8] {
        [UInt8(truncatingIfNeeded: self),
         UInt8(truncatingIfNeeded: self >> 8),
         UInt8(truncatingIfNeeded: self >> 16),
         UInt8(truncatingIfNeeded: self >> 24)]
    }
}

extension Array where Element == UInt8 {
    func uint32LE(at i: Int) -> UInt32 {
        UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }

    func int16LE(at i: Int) -> Int16 {
        Int16(bitPattern: UInt16(self[i]) | UInt16(self[i + 1]) << 8)
    }
}

extension Data {
    /// Upper-case hex without separators, e.g. "A8F6136B01" (the format nRF Connect accepts).
    var hexString: String {
        map { String(format: "%02X", $0) }.joined()
    }
}
