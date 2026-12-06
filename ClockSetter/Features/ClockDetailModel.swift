import Foundation
import Observation

/// State and actions of the clock screen: connect, read, set the time.
@MainActor
@Observable
final class ClockDetailModel {
    enum Phase: Equatable {
        case connecting
        case ready
        case working(String)
        case failed(String)
    }

    struct Reading: Equatable {
        let clockTime: LYWSD02.ClockTime
        /// Positive: clock fast. Negative: clock slow.
        let drift: TimeInterval
    }

    private(set) var phase: Phase = .connecting
    private(set) var reading: Reading?
    private(set) var battery: Int?
    private(set) var deviceInfo = DeviceInfo()
    private(set) var unit: LYWSD02.TemperatureUnit?
    private(set) var sensor: LYWSD02.SensorReading?
    /// True when the last temperature read failed: show "—" instead of a spinner.
    private(set) var sensorUnavailable = false
    /// Loaded when the Advanced settings sheet opens.
    private(set) var comfort: LYWSD02.ComfortRange?
    private(set) var comfortUnavailable = false

    /// From the last time read; `nil` on clocks that only report 5 bytes.
    var timeFormat: LYWSD02.TimeFormat? { reading?.clockTime.timeFormat }
    /// Result of the last action, shown under the Set time button.
    private(set) var message: String?

    var isBusy: Bool {
        switch phase {
        case .connecting, .working: true
        case .ready, .failed: false
        }
    }

    @ObservationIgnored private let clockID: UUID
    @ObservationIgnored private let bluetooth: BluetoothService
    @ObservationIgnored private let store: ClockStore
    @ObservationIgnored private var connection: ClockConnection?
    /// The temperature read in progress, so a second request waits for it instead of colliding.
    @ObservationIgnored private var sensorTask: Task<Void, Never>?

    init(clockID: UUID, bluetooth: BluetoothService, store: ClockStore) {
        self.clockID = clockID
        self.bluetooth = bluetooth
        self.store = store
    }

    /// Connects and reads everything. Also used for "Try again".
    func start() async {
        phase = .connecting
        message = nil
        do {
            let connection = try await connected()
            try await readTime(using: connection)
            battery = try? await connection.readBattery()
            unit = try? await connection.readUnit()
            deviceInfo = await connection.readDeviceInfo()
            phase = .ready
            // Last, because it waits for a notification: the rest of the screen is already up.
            await readSensor(using: connection)
        } catch {
            fail(error)
        }
    }

    func refresh() async {
        await perform("Reading…") { connection in
            try await self.readTime(using: connection)
            self.battery = try? await connection.readBattery()
            self.unit = try? await connection.readUnit()
            await self.readSensor(using: connection)
        }
    }

    /// Switches between 12- and 24-hour display. Only the format changes, not the time.
    func setTimeFormat(_ format: LYWSD02.TimeFormat) async {
        guard format != timeFormat else { return }
        await perform("Changing time format…") { connection in
            let after = try await connection.setTimeFormat(format, reserved: self.reading?.clockTime.reserved)
            self.reading = Reading(clockTime: after, drift: LYWSD02.drift(of: after, comparedTo: Date(), in: .current))
        }
    }

    /// Reads the comfort range from the clock. Called every time the settings sheet opens, so
    /// it always shows what the clock has now. If the screen is busy (connecting, setting the
    /// time), it waits for that to finish rather than skipping the read.
    func loadComfort() async {
        while isBusy {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }   // sheet closed
        }
        await perform("Reading comfort range…") { connection in
            do {
                self.comfort = try await connection.readComfort()
                self.comfortUnavailable = false
            } catch {
                self.comfortUnavailable = self.comfort == nil
            }
        }
    }

    /// Switches the clock's display between °C and °F.
    func setUnit(_ newUnit: LYWSD02.TemperatureUnit) async {
        guard newUnit != unit else { return }
        await perform("Changing unit…") { connection in
            self.unit = try await connection.setUnit(newUnit)
        }
    }

    /// Writes the phone's current time, reads it back and checks it.
    func setTime() async {
        await perform("Setting time…") { connection in
            let outcome = try await connection.syncTime()
            self.reading = Reading(clockTime: outcome.timeAfter, drift: outcome.driftAfter)
            self.battery = outcome.result.battery ?? self.battery
            self.store.recordSync(self.clockID, outcome.result)
            self.message = "Done. The clock now shows \(outcome.timeAfter.displayedTimeOfDay)."
        }
    }

    #if DEBUG
    /// Sets 12:34 today on purpose, so a later "Set time" visibly changes the clock.
    func setTestTime() async {
        await perform("Setting test time…") { connection in
            let testDate = Calendar.current.date(bySettingHour: 12, minute: 34, second: 0, of: Date()) ?? Date()
            let before = try await connection.readTime()
            let after = try await connection.setTime(LYWSD02.clockTime(for: testDate, in: .current), keepingFormatOf: before)
            self.reading = Reading(clockTime: after, drift: LYWSD02.drift(of: after, comparedTo: Date(), in: .current))
            // Checked, not assumed: the clock must really report 12:34 now.
            guard after.displayedTimeOfDay.hasPrefix("12:34") else {
                throw ClockError.operationFailed("The clock didn't take the test time: it shows \(after.displayedTimeOfDay).")
            }
            self.message = "Test time written: the clock shows 12:34 now. Tap Set time to fix it."
        }
    }
    #endif

    func stop() {
        bluetooth.disconnect(from: clockID)
        connection = nil
    }

    // MARK: - Private

    private func perform(_ label: String, _ action: (ClockConnection) async throws -> Void) async {
        guard !isBusy else { return }
        phase = .working(label)
        message = nil
        do {
            try await action(try await connected())
            phase = .ready
        } catch {
            fail(error)
        }
    }

    /// Reuses the connection, or reconnects if the clock dropped it.
    private func connected() async throws -> ClockConnection {
        if let connection, connection.isConnected { return connection }
        let connection = try await bluetooth.connect(to: clockID)
        try await connection.prepare()
        self.connection = connection
        return connection
    }

    private func readTime(using connection: ClockConnection) async throws {
        let time = try await connection.readTime()
        reading = Reading(clockTime: time, drift: LYWSD02.drift(of: time, comparedTo: Date(), in: .current))
    }

    private func readSensor(using connection: ClockConnection) async {
        if let running = sensorTask {
            await running.value
            return
        }
        let task = Task {
            do {
                self.sensor = try await connection.readSensorData()
                self.sensorUnavailable = false
            } catch {
                self.sensorUnavailable = self.sensor == nil
            }
        }
        sensorTask = task
        await task.value
        sensorTask = nil
    }

    private func fail(_ error: any Error) {
        phase = .failed(error.localizedDescription)
    }
}
