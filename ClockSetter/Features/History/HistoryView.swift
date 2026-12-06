import Charts
import SwiftUI

/// The clock's hourly history as charts and a list, plus a CSV export.
struct HistoryView: View {
    let clockID: UUID
    @Environment(BluetoothService.self) private var bluetooth
    @Environment(ClockStore.self) private var store
    @State private var model: HistoryModel?

    var body: some View {
        Group {
            if let model {
                HistoryContent(model: model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if model == nil {
                let model = HistoryModel(
                    clockID: clockID,
                    clockName: store.clock(clockID)?.name ?? "Clock",
                    bluetooth: bluetooth
                )
                self.model = model
                #if DEBUG
                if DebugOptions.openHistory { Task { await model.download() } }
                #endif
            }
        }
        .onDisappear { model?.stop() }
    }
}

private struct HistoryContent: View {
    @Bindable var model: HistoryModel

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $model.span) {
                    ForEach(HistoryModel.Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(model.isBusy)

                // Button and status as one block, centred: as separate rows, the separator under the
                // centred button started at the left and the status didn't line up with it.
                VStack(spacing: 12) {
                    Button {
                        Task { await model.download() }
                    } label: {
                        Text(model.records.isEmpty ? "Download" : "Download again")
                            .bold()
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.isBusy)

                    statusView
                }
                .padding(.vertical, 4)
            } footer: {
                Text("The clock stores the highest and lowest temperature and humidity of every hour.")
            }

            if let counts = model.counts {
                Section("Clock memory") {
                    LabeledContent("Hours stored", value: "\(counts.keptCount) (\(counts.keptCount / 24) days)")
                    LabeledContent("Record numbers", value: "\(counts.oldestIndex) – \(counts.newestIndex)")
                }
            }

            if !model.records.isEmpty {
                chartsSection
                summarySection
                recordsSection
            }
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch model.phase {
        case .idle:
            EmptyView()
        case .connecting:
            HStack(spacing: 8) {
                ProgressView()
                Text("Connecting…")
                    .foregroundStyle(.secondary)
            }
        case .downloading(let received, let expected):
            VStack(spacing: 6) {
                ProgressView(value: Double(received), total: Double(max(expected, 1)))
                Text("Downloading \(received) of \(expected) hours…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .done:
            let missing = model.expectedCount - model.records.count
            Label(missing > 0
                  ? "Got \(model.records.count) of \(model.expectedCount) hours (\(missing) didn't arrive)."
                  : "Got all \(model.records.count) hours.",
                  systemImage: missing > 0 ? "exclamationmark.circle" : "checkmark.circle.fill")
                .foregroundStyle(missing > 0 ? Color.orange : Color.green)
                .multilineTextAlignment(.center)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }
    }

    private var chartsSection: some View {
        Section("Charts") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Temperature (°C)").font(.subheadline.bold())
                RangeChart(records: model.records, color: .orange,
                           low: \.minTemperature, high: \.maxTemperature, unit: "°")
            }
            .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 8) {
                Text("Humidity (%)").font(.subheadline.bold())
                RangeChart(records: model.records, color: .blue,
                           low: { Double($0.minHumidity) }, high: { Double($0.maxHumidity) }, unit: " %")
            }
            .padding(.vertical, 4)
        }
    }

    private var summarySection: some View {
        Section("Summary") {
            if let first = model.records.first, let last = model.records.last {
                LabeledContent("From", value: ClockFormatting.dayAndTime(first.date))
                LabeledContent("To", value: ClockFormatting.dayAndTime(last.date))
            }
            if let t = model.temperatureRange {
                LabeledContent("Temperature", value: String(format: "%.1f – %.1f °C", t.lowerBound, t.upperBound))
            }
            if let h = model.humidityRange {
                LabeledContent("Humidity", value: "\(h.lowerBound) – \(h.upperBound) %")
            }
            if let csv = model.csvFile {
                ShareLink(item: csv) {
                    Label("Share raw data (CSV)", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    private var recordsSection: some View {
        Section("Hours, newest first") {
            ForEach(model.records.reversed()) { record in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(ClockFormatting.dayAndTime(record.date))
                            .monospacedDigit()
                        Spacer()
                        Text(String(format: "%.1f – %.1f °C", record.minTemperature, record.maxTemperature))
                        Text("\(record.minHumidity)–\(record.maxHumidity) %")
                            .frame(minWidth: 70, alignment: .trailing)
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    Text("#\(record.index) · \(record.raw.hexString)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A band from the hourly low to the hourly high, with the midpoint as a line.
private struct RangeChart: View {
    let records: [LYWSD02.HistoryRecord]
    let color: Color
    let low: (LYWSD02.HistoryRecord) -> Double
    let high: (LYWSD02.HistoryRecord) -> Double
    /// Appended to the axis numbers: "°" or " %".
    let unit: String

    /// One decimal when the values only move a little (e.g. 23.7–24.2), so the axis labels differ.
    private var axisDecimals: Int {
        let lows = records.map(low), highs = records.map(high)
        guard let bottom = lows.min(), let top = highs.max() else { return 0 }
        return top - bottom < 4 ? 1 : 0
    }

    private var spansMoreThanTwoDays: Bool {
        guard let first = records.first, let last = records.last else { return false }
        return last.date.timeIntervalSince(first.date) > 2 * 86_400
    }

    var body: some View {
        Chart(records) { record in
            AreaMark(
                x: .value("Time", record.date),
                yStart: .value("Low", low(record)),
                yEnd: .value("High", high(record))
            )
            .foregroundStyle(color.opacity(0.3))
            LineMark(
                x: .value("Time", record.date),
                y: .value("Middle", (low(record) + high(record)) / 2)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 1.5))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        // Axis labels built by hand, like the rest of the app (see ClockFormatting).
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(spansMoreThanTwoDays ? ClockFormatting.shortDay(date) : ClockFormatting.hourMinute(date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(String(format: "%.\(axisDecimals)f", number) + unit)
                    }
                }
            }
        }
        .frame(height: 180)
    }
}
