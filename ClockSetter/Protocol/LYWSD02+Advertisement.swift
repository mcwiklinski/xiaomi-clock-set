import Foundation

/// Recognising the clocks from what they broadcast, before connecting.
///
/// The clocks advertise no name. They do broadcast two Xiaomi "MiBeacon" frames:
/// - service data under UUID `FE95`: frame control, product ID, counter, encrypted sensor data;
/// - manufacturer data (company `0x038F`): frame control, product ID, counter, MAC address.
/// See README.md, "Finding the clocks".
extension LYWSD02 {

    /// 16-bit UUID of Xiaomi's service data.
    static let xiaomiServiceDataUUID = "FE95"
    /// Xiaomi's Bluetooth company identifier, first 2 bytes (LE) of the manufacturer data.
    static let xiaomiCompanyID: UInt16 = 0x038F

    /// Xiaomi product IDs of supported clocks.
    static let clockModels: [UInt16: String] = [
        0x2542: "LYWSD02MMC",   // confirmed on both test clocks
        0x045B: "LYWSD02",      // original model; not checked on a real device
    ]

    struct MiBeacon: Equatable, Sendable {
        var frameControl: UInt16
        var productID: UInt16
        var counter: UInt8
        /// "A4:C1:38:11:22:33", when the frame includes the MAC (frame control bit 4).
        var mac: String?
    }

    /// Parses a MiBeacon frame: frame control (2, LE), product ID (2, LE), counter (1),
    /// then the MAC (6, byte-reversed) if frame control bit 4 is set.
    static func parseMiBeacon(_ data: Data) -> MiBeacon? {
        let bytes = [UInt8](data)
        guard bytes.count >= 5 else { return nil }
        let frameControl = UInt16(bytes[0]) | UInt16(bytes[1]) << 8
        var mac: String?
        if frameControl & 0x0010 != 0, bytes.count >= 11 {
            mac = bytes[5..<11].reversed().map { String(format: "%02X", $0) }.joined(separator: ":")
        }
        return MiBeacon(
            frameControl: frameControl,
            productID: UInt16(bytes[2]) | UInt16(bytes[3]) << 8,
            counter: bytes[4],
            mac: mac
        )
    }

    /// Manufacturer data as iOS delivers it: the company ID (LE) comes first.
    static func parseManufacturerData(_ data: Data) -> MiBeacon? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, UInt16(bytes[0]) | UInt16(bytes[1]) << 8 == xiaomiCompanyID else { return nil }
        return parseMiBeacon(Data(bytes.dropFirst(2)))
    }

    /// "A4:C1:38:11:22:33" → "…22:33": enough to tell two clocks apart.
    static func shortAddress(_ mac: String) -> String {
        "…" + mac.suffix(5)
    }

    /// What the scan shows for a recognised clock.
    struct ClockAdvertisement: Equatable, Sendable {
        var model: String?
        var mac: String?
    }

    /// Returns non-nil when an advertisement looks like a supported clock: a known Xiaomi product ID
    /// in either frame, or (once iOS has learned it) a name starting with "LYWSD02".
    static func identifyClock(name: String?, serviceData: Data?, manufacturerData: Data?) -> ClockAdvertisement? {
        let fromService = serviceData.flatMap(parseMiBeacon)
        let fromManufacturer = manufacturerData.flatMap(parseManufacturerData)
        let model = [fromService?.productID, fromManufacturer?.productID]
            .compactMap { $0 }
            .compactMap { clockModels[$0] }
            .first
        guard model != nil || isClockName(name) else { return nil }
        return ClockAdvertisement(model: model, mac: fromManufacturer?.mac ?? fromService?.mac)
    }
}
