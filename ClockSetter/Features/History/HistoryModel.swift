import Foundation
import Observation

/// Downloads a clock's hourly history.
@MainActor
@Observable
final class HistoryModel {
    enum Span: String, CaseIterable, Identifiable {
        case day = "24 h", week = "7 days", month = "30 days", all = "All"
        var id: Self { self }

        var hours: Int {
            switch self {
            case .day: 24
            case .week: 7 * 24
            case .month: 30 * 24
            case .all: .max
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case connecting
        case downloading(received: Int, expected: Int)
        case done
        case failed(String)
    }

    var span: Span = .week
    private(set) var phase: Phase = .idle
    private(set) var counts: LYWSD02.HistoryCounts?
    /// Oldest first.
    private(set) var records: [LYWSD02.HistoryRecord] = []
    private(set) var expectedCount = 0
    private(set) var csvFile: URL?

    var isBusy: Bool {
        switch phase {
        case .connecting, .downloading: true
        case .idle, .done, .failed: false
        }
    }

    @ObservationIgnored private let clockID: UUID
    @ObservationIgnored private let clockName: String
    @ObservationIgnored private let bluetooth: BluetoothService

    init(clockID: UUID, clockName: String, bluetooth: BluetoothService) {
        self.clockID = clockID
        self.clockName = clockName
        self.bluetooth = bluetooth
    }

    func download() async {
        guard !isBusy else { return }
        phase = .connecting
        csvFile = nil
        #if DEBUG
        if DebugOptions.demoClocks {
            let demo = DebugOptions.demoHistory(hours: span.hours)
            counts = demo.counts
            expectedCount = demo.records.count
            finish(with: demo.records)
            return
        }
        #endif
        do {
            let connection = try await bluetooth.connect(to: clockID)
            try await connection.prepare()
            let counts = try await connection.readHistoryCounts()
            self.counts = counts
            let start = counts.startIndex(forLast: span.hours)
            let expected = counts.recordCount(from: start)
            expectedCount = expected
            phase = .downloading(received: 0, expected: expected)
            let records = try await connection.downloadHistory(from: start, count: expected) { [weak self] received in
                self?.phase = .downloading(received: received, expected: expected)
            }
            finish(with: records)
        } catch {
            phase = .failed(error.localizedDescription)
        }
        bluetooth.disconnect(from: clockID)
    }

    func stop() {
        bluetooth.disconnect(from: clockID)
    }

    // MARK: - Summary

    var temperatureRange: ClosedRange<Double>? {
        guard let low = records.map(\.minTemperature).min(),
              let high = records.map(\.maxTemperature).max() else { return nil }
        return low...max(low, high)
    }

    var humidityRange: ClosedRange<Int>? {
        guard let low = records.map(\.minHumidity).min(),
              let high = records.map(\.maxHumidity).max() else { return nil }
        return low...max(low, high)
    }

    // MARK: - Private

    private func finish(with records: [LYWSD02.HistoryRecord]) {
        self.records = records
        csvFile = writeCSV(records)
        phase = .done
    }

    private func writeCSV(_ records: [LYWSD02.HistoryRecord]) -> URL? {
        var lines = ["index,unix_time,local_time,raw_hex,max_temp_c,max_humidity,min_temp_c,min_humidity"]
        for r in records {
            lines.append([
                String(r.index), String(r.timestamp), ClockFormatting.isoMinute(r.date), r.raw.hexString,
                String(format: "%.2f", r.maxTemperature), String(r.maxHumidity),
                String(format: "%.2f", r.minTemperature), String(r.minHumidity),
            ].joined(separator: ","))
        }
        let safeName = clockName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName) history.csv")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
