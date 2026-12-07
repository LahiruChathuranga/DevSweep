import SwiftUI
import Charts
import DevSweepKit

struct HistoryView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmClear = false
    @State private var timelineMode: TimelineMode = .cumulative

    enum TimelineMode: String, CaseIterable, Identifiable {
        case cumulative = "Cumulative"
        case perRun = "Per Cleanup"
        var id: String { rawValue }
    }

    var body: some View {
        let model = environment.history
        Group {
            if model.records.isEmpty {
                ContentUnavailableView("No cleanups yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Cleanups you run will be charted and listed here."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                        kpiStrip(model)
                        timelineCard(model.records)
                        categoryCard(model.records)
                        runsCard(model.records)
                    }
                    .padding(28)
                }
            }
        }
        .navigationTitle("Cleanup History")
        .toolbar {
            ToolbarItem {
                Button("Clear History", role: .destructive) { confirmClear = true }
                    .disabled(model.records.isEmpty)
            }
        }
        .confirmationDialog("Clear cleanup history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { Task { await model.clear() } }
        } message: {
            Text("This only removes the log. It doesn't restore or delete any files.")
        }
        .task { await model.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cleanup History")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Space recovered across all confirmed cleanups.")
                .foregroundStyle(.secondary)
        }
    }

    private func kpiStrip(_ model: HistoryViewModel) -> some View {
        let largest = HistoryChartData.largestCleanupBytes(from: model.records)
        return HStack(spacing: 16) {
            kpiCard(title: "Total Recovered", value: ByteFormat.string(model.totalBytes),
                    symbol: "arrow.down.circle.fill", color: .accentColor)
            kpiCard(title: "Cleanups Run", value: "\(model.records.count)",
                    symbol: "checkmark.circle.fill", color: .green)
            kpiCard(title: "Largest Cleanup", value: ByteFormat.string(largest),
                    symbol: "flame.fill", color: .orange)
        }
    }

    private func kpiCard(title: String, value: String, symbol: String, color: Color) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                Text(value)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private func timelineCard(_ records: [CleanupRecord]) -> some View {
        let points = HistoryChartData.timelinePoints(from: records)
        if !points.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Space recovered over time").font(.headline)
                        Spacer()
                        Picker("Mode", selection: $timelineMode) {
                            ForEach(TimelineMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 200)
                    }

                    Chart(points) { point in
                        switch timelineMode {
                        case .cumulative:
                            AreaMark(
                                x: .value("Date", point.date),
                                y: .value("Recovered", point.cumulativeBytes)
                            )
                            .foregroundStyle(Color.accentColor.opacity(0.18))
                            LineMark(
                                x: .value("Date", point.date),
                                y: .value("Recovered", point.cumulativeBytes)
                            )
                            .foregroundStyle(Color.accentColor)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            PointMark(
                                x: .value("Date", point.date),
                                y: .value("Recovered", point.cumulativeBytes)
                            )
                            .foregroundStyle(Color.accentColor)
                        case .perRun:
                            BarMark(
                                x: .value("Date", point.date),
                                y: .value("Recovered", point.bytes)
                            )
                            .foregroundStyle(Color.accentColor.opacity(0.85))
                            .cornerRadius(4)
                        }
                    }
                    .chartYAxis {
                        AxisMarks { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let bytes = value.as(Int64.self) {
                                    Text(ByteFormat.string(bytes)).font(.caption2)
                                }
                            }
                        }
                    }
                    .frame(height: 180)
                }
            }
        }
    }

    @ViewBuilder
    private func categoryCard(_ records: [CleanupRecord]) -> some View {
        let totals = HistoryChartData.categoryTotals(from: records)
        if !totals.isEmpty {
            let entries = totals.map { total in
                RankedBarEntry(id: total.id, label: total.name, bytes: total.bytes,
                               color: color(forCategoryName: total.name))
            }
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recovered by category").font(.headline)
                    RankedBarChart(entries: entries)
                }
            }
        }
    }

    private func runsCard(_ records: [CleanupRecord]) -> some View {
        let maxBytes = max(records.map(\.bytesRecovered).max() ?? 1, 1)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Cleanup log").font(.headline)
                Divider()
                ForEach(records) { record in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(record.paths, id: \.self) { path in
                                Text((path as NSString).abbreviatingWithTildeInPath)
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.categoryNames.joined(separator: ", "))
                                Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ProportionalRowBar(fraction: Double(record.bytesRecovered) / Double(maxBytes),
                                               color: .accentColor)
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(ByteFormat.string(record.bytesRecovered)).monospacedDigit()
                                Text("\(record.itemCount) items" + (record.failedCount > 0 ? " · \(record.failedCount) failed" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 96, alignment: .trailing)
                        }
                    }
                    if record.id != records.last?.id { Divider() }
                }
            }
        }
    }

    private func color(forCategoryName name: String) -> Color {
        StorageCategory.allCases.first { $0.displayName == name }?.color ?? .accentColor
    }
}
