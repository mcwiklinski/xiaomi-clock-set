import CoreBluetooth
import Observation

/// CoreBluetooth UUIDs. MainActor-isolated because `CBUUID` isn't `Sendable`.
@MainActor
enum GATT {
    static let clockService = CBUUID(string: LYWSD02.UUIDs.service)
    static let time = CBUUID(string: LYWSD02.UUIDs.time)
    static let battery = CBUUID(string: LYWSD02.UUIDs.battery)
    static let units = CBUUID(string: LYWSD02.UUIDs.units)
    static let sensorData = CBUUID(string: LYWSD02.UUIDs.sensorData)
    static let historyCounts = CBUUID(string: LYWSD02.UUIDs.historyCounts)
    static let historyIndex = CBUUID(string: LYWSD02.UUIDs.historyIndex)
    static let history = CBUUID(string: LYWSD02.UUIDs.history)
    static let comfort = CBUUID(string: LYWSD02.UUIDs.comfort)
    static let deviceInformation = CBUUID(string: "180A")
    static let modelNumber = CBUUID(string: "2A24")
    static let firmwareRevision = CBUUID(string: "2A26")
    static let xiaomiServiceData = CBUUID(string: LYWSD02.xiaomiServiceDataUUID)
}

/// A clock seen while scanning.
struct DiscoveredClock: Identifiable, Equatable, Sendable {
    let id: UUID
    var model: String?
    var mac: String?
    var rssi: Int
    var lastSeen: Date

    /// "Clock …22:33": the end of the MAC tells the clocks apart.
    var displayName: String {
        mac.map { "Clock " + LYWSD02.shortAddress($0) } ?? "Clock"
    }

    /// 0…1 for the signal-bars icon: −90 dBm and below is empty, −40 dBm and above is full.
    var signalStrength: Double {
        min(max(Double(rssi + 90) / 50, 0), 1)
    }
}

/// Owns the `CBCentralManager`: Bluetooth state, scanning, connecting and disconnecting.
/// Everything runs on the main thread (the central manager uses the main queue).
@MainActor
@Observable
final class BluetoothService: NSObject {
    private(set) var state: CBManagerState = .unknown
    /// Clocks seen recently, strongest signal first.
    private(set) var clocks: [DiscoveredClock] = []
    private(set) var isScanning = false

    @ObservationIgnored private var central: CBCentralManager!
    @ObservationIgnored private var wantsScan = false
    @ObservationIgnored private var pruneTask: Task<Void, Never>?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var connections: [UUID: ClockConnection] = [:]
    /// Connections being opened, so a second request for the same clock waits for the first
    /// (e.g. the Shortcuts action while that clock's screen is connecting) instead of cancelling it.
    @ObservationIgnored private var openingConnections: [UUID: Task<ClockConnection, any Error>] = [:]
    @ObservationIgnored private let operations = PendingOperations()

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    /// True when Bluetooth can be used right now.
    var isAvailable: Bool {
        #if DEBUG
        if DebugOptions.demoClocks { return true }   // simulator screenshots: no warning banner
        #endif
        return state == .poweredOn
    }

    /// A message to show when Bluetooth can't be used, or nil.
    var problem: String? {
        #if DEBUG
        if DebugOptions.demoClocks { return nil }
        #endif
        return switch state {
        case .poweredOn, .unknown, .resetting:
            nil
        case .poweredOff:
            "Bluetooth is off. Turn it on in Control Center or Settings."
        case .unauthorized:
            "Xiaomi Clock Set isn't allowed to use Bluetooth. Allow it in Settings → Privacy & Security → Bluetooth."
        case .unsupported:
            "This device doesn't support Bluetooth LE."
        @unknown default:
            nil
        }
    }

    /// Right after launch the state is `.unknown` for a moment. Waits until iOS reports a real
    /// state (or the timeout passes), e.g. when the Shortcuts action starts the app.
    func waitUntilReady(timeout: Duration = .seconds(3)) async {
        let deadline = ContinuousClock.now + timeout
        while state == .unknown || state == .resetting, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Scanning

    func startScan() {
        wantsScan = true
        #if DEBUG
        if DebugOptions.demoClocks {
            clocks = Self.demoClocks
            return
        }
        #endif
        guard state == .poweredOn, !isScanning else { return }
        clocks = []
        // No service filter: the clock's own service isn't in its advertisement.
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        isScanning = true
        pruneTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                self.pruneStale()
            }
        }
    }

    func stopScan() {
        wantsScan = false
        pruneTask?.cancel()
        pruneTask = nil
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
    }

    private func pruneStale() {
        let cutoff = Date().addingTimeInterval(-10)
        clocks.removeAll { $0.lastSeen < cutoff }
    }

    // MARK: - Connecting

    func connect(to id: UUID) async throws -> ClockConnection {
        if let existing = connections[id], existing.isConnected {
            return existing
        }
        if let opening = openingConnections[id] {
            return try await opening.value
        }
        let task = Task { try await self.openConnection(to: id) }
        openingConnections[id] = task
        defer { openingConnections[id] = nil }
        return try await task.value
    }

    private func openConnection(to id: UUID) async throws -> ClockConnection {
        guard state == .poweredOn else {
            throw ClockError.bluetoothUnavailable(problem ?? "Bluetooth isn't ready yet.")
        }
        guard let peripheral = peripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else {
            throw ClockError.notFound
        }
        peripherals[id] = peripheral
        stopScan()

        let connection = ClockConnection(peripheral: peripheral)
        connections[id] = connection
        do {
            // CoreBluetooth never gives up on its own, so the timeout is ours.
            _ = try await operations.run(connectKey(id), timeout: .seconds(10)) {
                central.connect(peripheral)
            }
        } catch {
            central.cancelPeripheralConnection(peripheral)
            connections[id] = nil
            // No answer at all while connecting: out of range, or held by another device.
            throw error as? ClockError == .timeout ? ClockError.unreachable : error
        }
        return connection
    }

    func disconnect(from id: UUID) {
        operations.finish(connectKey(id), error: ClockError.cancelled)
        if let peripheral = peripherals[id] {
            central.cancelPeripheralConnection(peripheral)
        }
        connections[id]?.handleDisconnect()
        connections[id] = nil
    }

    private func connectKey(_ id: UUID) -> String { "connect \(id)" }
}

// Called on the main queue, so `@preconcurrency` (main-actor check at runtime) is safe.
extension BluetoothService: @preconcurrency CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        if state == .poweredOn {
            if wantsScan { startScan() }
            return
        }
        // Bluetooth went away: scanning stopped and every connection is gone.
        pruneTask?.cancel()
        pruneTask = nil
        isScanning = false
        clocks = []
        let error = ClockError.bluetoothUnavailable(problem ?? "Bluetooth isn't available.")
        operations.failAll(error)
        for connection in connections.values { connection.handleDisconnect() }
        connections = [:]
        #if DEBUG
        // The simulator reports "unsupported" at some point after launch; keep the demo list.
        if DebugOptions.demoClocks && wantsScan { clocks = Self.demoClocks }
        #endif
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data]
        let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        guard let advertisement = LYWSD02.identifyClock(
            name: name,
            serviceData: serviceData?[GATT.xiaomiServiceData],
            manufacturerData: manufacturerData
        ) else { return }

        let rssi = RSSI.intValue
        guard rssi != 127 else { return }   // 127 = not available

        let id = peripheral.identifier
        peripherals[id] = peripheral
        if let index = clocks.firstIndex(where: { $0.id == id }) {
            // Smooth the signal a little so the list doesn't jump around.
            clocks[index].rssi = (clocks[index].rssi * 2 + rssi) / 3
            clocks[index].lastSeen = Date()
            clocks[index].model = advertisement.model ?? clocks[index].model
            clocks[index].mac = advertisement.mac ?? clocks[index].mac
        } else {
            clocks.append(DiscoveredClock(
                id: id, model: advertisement.model, mac: advertisement.mac, rssi: rssi, lastSeen: Date()
            ))
        }
        clocks.sort { $0.rssi > $1.rssi }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        operations.finish(connectKey(peripheral.identifier))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        operations.finish(
            connectKey(peripheral.identifier),
            error: ClockError.connectionFailed(error?.localizedDescription)
        )
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        let id = peripheral.identifier
        operations.finish(connectKey(id), error: ClockError.disconnected)
        connections[id]?.handleDisconnect()
        connections[id] = nil
    }
}
