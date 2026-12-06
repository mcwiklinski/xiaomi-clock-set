import CoreBluetooth

struct DeviceInfo: Equatable, Sendable {
    var model: String?
    var firmware: String?
}

struct SyncOutcome: Equatable, Sendable {
    var result: SyncResult
    var timeAfter: LYWSD02.ClockTime
    var driftAfter: TimeInterval
}

/// One connected clock: finds its services and reads and writes its characteristics.
@MainActor
final class ClockConnection: NSObject {
    let peripheral: CBPeripheral
    private let operations = PendingOperations()
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var isPrepared = false
    /// Receivers for streams of notifications (history), instead of one-shot reads.
    private var notificationHandlers: [CBUUID: (Data) -> Void] = [:]

    var isConnected: Bool { peripheral.state == .connected }

    init(peripheral: CBPeripheral) {
        self.peripheral = peripheral
        super.init()
        peripheral.delegate = self
    }

    /// Finds the clock's service and characteristics. Throws `.notAClock` if the service is missing.
    func prepare() async throws {
        guard !isPrepared else { return }

        _ = try await operations.run("services") {
            peripheral.discoverServices([GATT.clockService, GATT.deviceInformation])
        }
        let services = peripheral.services ?? []
        guard let clockService = services.first(where: { $0.uuid == GATT.clockService }) else {
            throw ClockError.notAClock
        }
        _ = try await operations.run(characteristicsKey(clockService)) {
            peripheral.discoverCharacteristics(
                [GATT.time, GATT.battery, GATT.units, GATT.sensorData,
                 GATT.historyCounts, GATT.historyIndex, GATT.history, GATT.comfort],
                for: clockService
            )
        }
        guard characteristics[GATT.time] != nil else {
            throw ClockError.missingCharacteristic("time")
        }
        // Model and firmware are nice to have; don't fail without them.
        if let info = services.first(where: { $0.uuid == GATT.deviceInformation }) {
            _ = try? await operations.run(characteristicsKey(info)) {
                peripheral.discoverCharacteristics([GATT.modelNumber, GATT.firmwareRevision], for: info)
            }
        }
        isPrepared = true
    }

    // MARK: - Clock operations

    func readTime() async throws -> LYWSD02.ClockTime {
        try LYWSD02.decodeTime(try await read(GATT.time, name: "time"))
    }

    /// Reads the clock's time, writes the phone's time, reads it back and checks it.
    /// Used by both Sync all and the clock screen's Set time. Keeps the 12/24-hour setting.
    func syncTime(in timeZone: TimeZone = .current) async throws -> SyncOutcome {
        let before = try await readTime()
        let driftBefore = LYWSD02.drift(of: before, comparedTo: Date(), in: timeZone)
        let battery = try? await readBattery()

        // The clock counts whole seconds; +0.5 s rounds instead of truncating.
        let after = try await setTime(
            LYWSD02.clockTime(for: Date().addingTimeInterval(0.5), in: timeZone),
            keepingFormatOf: before
        )
        let driftAfter = LYWSD02.drift(of: after, comparedTo: Date(), in: timeZone)
        guard abs(driftAfter) <= 2 else { throw ClockError.verificationFailed(driftAfter) }

        return SyncOutcome(
            result: SyncResult(date: Date(), driftBefore: driftBefore, battery: battery),
            timeAfter: after,
            driftAfter: driftAfter
        )
    }

    /// Sets the time and returns what the clock reports afterwards.
    ///
    /// The LYWSD02MMC applies the time only from the 5-byte form: from a 7-byte write it takes the
    /// 12/24-hour format but not the time (found on 2026-12-05; drslid's dashboard even sends
    /// timestamp 0 in its format write). So the time goes out as 5 bytes, and if that reset the
    /// format, the format from `before` is written back.
    func setTime(_ time: LYWSD02.ClockTime, keepingFormatOf before: LYWSD02.ClockTime) async throws -> LYWSD02.ClockTime {
        var fiveBytes = time
        fiveBytes.reserved = nil
        fiveBytes.formatByte = nil
        try await writeTime(fiveBytes)

        let after = try await readTime()
        if let wanted = before.timeFormat, after.timeFormat != wanted {
            return try await setTimeFormat(wanted, reserved: before.reserved)
        }
        return after
    }

    /// Switches the 12/24-hour format (7-byte write) and returns what the clock reports afterwards.
    /// Carries the phone's current time too, in case some firmware does apply it.
    func setTimeFormat(
        _ format: LYWSD02.TimeFormat,
        reserved: UInt8?,
        in timeZone: TimeZone = .current
    ) async throws -> LYWSD02.ClockTime {
        var time = LYWSD02.clockTime(for: Date().addingTimeInterval(0.5), in: timeZone)
        time.reserved = reserved ?? 0
        time.formatByte = format.byte
        try await writeTime(time)

        let after = try await readTime()
        guard after.timeFormat == format else {
            throw ClockError.operationFailed(
                "The clock didn't switch to the \(format == .twelveHour ? "12" : "24")-hour format."
            )
        }
        return after
    }

    func readBattery() async throws -> Int {
        try LYWSD02.decodeBattery(try await read(GATT.battery, name: "battery"))
    }

    /// Read only: the tested clocks accept a write but keep the old range (tested 2026-12-05).
    func readComfort() async throws -> LYWSD02.ComfortRange {
        try LYWSD02.decodeComfort(try await read(GATT.comfort, name: "comfort range"))
    }

    func readUnit() async throws -> LYWSD02.TemperatureUnit {
        try LYWSD02.decodeUnit(try await read(GATT.units, name: "temperature unit"))
    }

    /// Writes the unit and returns what the clock reports afterwards.
    func setUnit(_ unit: LYWSD02.TemperatureUnit) async throws -> LYWSD02.TemperatureUnit {
        try await write(LYWSD02.encodeUnit(unit), to: GATT.units, name: "temperature unit")
        return try await readUnit()
    }

    /// Current temperature and humidity. The clock sends these as a notification (as the
    /// `h4/lywsd02` client reads them), so: subscribe, take the first value, unsubscribe.
    func readSensorData() async throws -> LYWSD02.SensorReading {
        guard let characteristic = characteristics[GATT.sensorData] else {
            throw ClockError.missingCharacteristic("temperature")
        }
        defer { peripheral.setNotifyValue(false, for: characteristic) }
        let data = try await operations.run(readKey(characteristic), timeout: .seconds(8)) {
            peripheral.setNotifyValue(true, for: characteristic)
        } ?? Data()
        return try LYWSD02.decodeSensorData(data)
    }

    // MARK: - History

    func readHistoryCounts() async throws -> LYWSD02.HistoryCounts {
        try LYWSD02.decodeHistoryCounts(try await read(GATT.historyCounts, name: "history count"))
    }

    /// Downloads the records from `start` to the newest (`count` of them).
    ///
    /// Subscribes first, then writes the start index (the order headdirt/lywsd uses, so no record
    /// is missed), then collects notifications until all arrived, nothing came for 5 s, or the
    /// overall time limit passed. Returns what arrived, oldest first; may be fewer than `count`.
    func downloadHistory(
        from start: UInt32,
        count: Int,
        progress: @escaping (Int) -> Void
    ) async throws -> [LYWSD02.HistoryRecord] {
        guard let historyCharacteristic = characteristics[GATT.history],
              characteristics[GATT.historyIndex] != nil else {
            throw ClockError.missingCharacteristic("history")
        }

        let collector = HistoryCollector(start: start)
        notificationHandlers[GATT.history] = { data in
            collector.receive(data)
            progress(collector.records.count)
        }
        defer {
            notificationHandlers[GATT.history] = nil
            if isConnected { peripheral.setNotifyValue(false, for: historyCharacteristic) }
        }

        _ = try await operations.run(notifyKey(historyCharacteristic)) {
            peripheral.setNotifyValue(true, for: historyCharacteristic)
        }
        try await write(LYWSD02.encodeHistoryIndex(start), to: GATT.historyIndex, name: "history index")
        collector.lastActivity = .now

        // Generous overall limit: at least 30 s, or 0.2 s per record.
        let deadline = ContinuousClock.now + .seconds(max(30, count / 5))
        while collector.records.count < count {
            try await Task.sleep(for: .milliseconds(200))
            guard isConnected else { throw ClockError.disconnected }
            if ContinuousClock.now - collector.lastActivity > .seconds(5) { break }
            if ContinuousClock.now > deadline { break }
        }
        return collector.records.values.sorted { $0.index < $1.index }
    }

    func readDeviceInfo() async -> DeviceInfo {
        DeviceInfo(
            model: try? await readString(GATT.modelNumber, name: "model"),
            firmware: try? await readString(GATT.firmwareRevision, name: "firmware")
        )
    }

    /// Called by `BluetoothService` when the connection ends.
    func handleDisconnect() {
        isPrepared = false
        characteristics = [:]
        operations.failAll(ClockError.disconnected)
    }

    // MARK: - Reading and writing

    /// Private on purpose: a 7-byte write silently ignores the time (see `setTime`), so the only
    /// ways to change the clock are `setTime` and `setTimeFormat`.
    private func writeTime(_ time: LYWSD02.ClockTime) async throws {
        try await write(LYWSD02.encodeTime(time), to: GATT.time, name: "time")
    }

    private func read(_ uuid: CBUUID, name: String) async throws -> Data {
        guard let characteristic = characteristics[uuid] else {
            throw ClockError.missingCharacteristic(name)
        }
        return try await operations.run(readKey(characteristic)) {
            peripheral.readValue(for: characteristic)
        } ?? Data()
    }

    private func write(_ data: Data, to uuid: CBUUID, name: String) async throws {
        guard let characteristic = characteristics[uuid] else {
            throw ClockError.missingCharacteristic(name)
        }
        _ = try await operations.run(writeKey(characteristic)) {
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        }
    }

    private func readString(_ uuid: CBUUID, name: String) async throws -> String {
        let data = try await read(uuid, name: name)
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .controlCharacters.union(.whitespaces))
    }

    private func notifyKey(_ characteristic: CBCharacteristic) -> String { "notify \(characteristic.uuid.uuidString)" }
    private func characteristicsKey(_ service: CBService) -> String { "characteristics \(service.uuid.uuidString)" }
    private func readKey(_ characteristic: CBCharacteristic) -> String { "read \(characteristic.uuid.uuidString)" }
    private func writeKey(_ characteristic: CBCharacteristic) -> String { "write \(characteristic.uuid.uuidString)" }

    private func failure(_ error: (any Error)?, _ action: String) -> ClockError? {
        error.map { ClockError.operationFailed("\(action) failed: \($0.localizedDescription)") }
    }
}

// Callbacks arrive on the main queue (the central manager's queue).
extension ClockConnection: @preconcurrency CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        operations.finish("services", error: failure(error, "Finding services"))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        for characteristic in service.characteristics ?? [] {
            characteristics[characteristic.uuid] = characteristic
        }
        operations.finish(characteristicsKey(service), error: failure(error, "Finding characteristics"))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if let handler = notificationHandlers[characteristic.uuid], let value = characteristic.value {
            handler(value)
            return
        }
        operations.finish(readKey(characteristic), value: characteristic.value, error: failure(error, "Reading"))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        // For readSensorData only failures matter (the value arrives in didUpdateValueFor);
        // downloadHistory waits for this confirmation before writing the start index.
        let failure = failure(error, "Subscribing")
        if let failure {
            operations.finish(readKey(characteristic), error: failure)
        }
        operations.finish(notifyKey(characteristic), error: failure)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        operations.finish(writeKey(characteristic), error: failure(error, "Writing"))
    }
}

/// Gathers history notifications, keyed by record index (duplicates and records before `start`
/// are dropped).
@MainActor
private final class HistoryCollector {
    let start: UInt32
    private(set) var records: [UInt32: LYWSD02.HistoryRecord] = [:]
    var lastActivity = ContinuousClock.now

    init(start: UInt32) {
        self.start = start
    }

    func receive(_ data: Data) {
        lastActivity = .now
        guard let record = try? LYWSD02.decodeHistoryRecord(data), record.index >= start else { return }
        records[record.index] = record
    }
}
