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
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Cleanup History",
                dotColor: .green,
                badge: model.records.isEmpty ? nil : ByteFormat.string(model.totalBytes)
            ) {
                if !model.records.isEmpty {
                    Button("Clear History", role: .destructive) { confirmClear = true }
                        .controlSize(.small)
                }
            }
            if model.records.isEmpty {
                ZStack {
                    DotGridBackground()
                    ContentUnavailableView("No cleanups yet", systemImage: "clock.arrow.circlepath",
                                           description: Text("Cleanups you run will be charted and listed here."))
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(model.records)
                        kpiStrip(model)
                        HStack(alignment: .top, spacing: 16) {
                            timelineCard(model.records)
                                .frame(maxWidth: .infinity)
                            categoryCard(model.records)
                                .frame(width: 290)
                        }
                        runsCard(model.records)
                    }
                    .padding(22)
                }
            }
        }
        .confirmationDialog("Clear cleanup history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { Task { await model.clear() } }
        } message: {
            Text("This only removes the log. It doesn't restore or delete any files.")
        }
        .task { await model.load() }
    }

    private func header(_ records: [CleanupRecord]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cleanup History")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            if let earliest = records.map(\.date).min() {
                Text("Since \(earliest.formatted(date: .long, time: .omitted))")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func kpiStrip(_ model: HistoryViewModel) -> some View {
        let largest = HistoryChartData.largestCleanupBytes(from: model.records)
        let largestRecord = model.records.max { $0.bytesRecovered < $1.bytesRecovered }
        let diskSubtitle: String = {
            if let total = environment.overview.volume?.totalBytes, total > 0 {
                let pct = Int((Double(model.totalBytes) / Double(total) * 100).rounded())
                return "About \(pct)% of this disk"
            }
            return "Across all confirmed cleanups"
        }()

        return HStack(spacing: 14) {
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    CardEyebrow("Total Recovered")
                    Text(ByteFormat.string(model.totalBytes))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.green)
                    Text(diskSubtitle)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    CardEyebrow("Cleanups Run")
                    Text("\(model.records.count)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("\(model.records.reduce(0) { $0 + $1.itemCount }) items cleaned")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    CardEyebrow("Largest Cleanup")
                    Text(ByteFormat.string(largest))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(largestRecord.map { "\($0.date.formatted(.dateTime.month().day())) · \($0.itemCount) items" } ?? "—")
                        .font(.caption).foregroundStyle(.secondary)
                }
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
                        .frame(width: 190)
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
                    .frame(height: 190)
                }
            }
        }
    }

    @ViewBuilder
    private func categoryCard(_ records: [CleanupRecord]) -> some View {
        let totals = HistoryChartData.categoryTotals(from: records)
        let maxBytes = max(totals.map(\.bytes).max() ?? 1, 1)
        if !totals.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recovered by category").font(.headline)
                    ForEach(totals) { total in
                        let tint = color(forCategoryName: total.name)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Circle().fill(tint).frame(width: 7, height: 7)
                                Text(total.name).font(.caption.weight(.medium))
                                Spacer()
                                Text(ByteFormat.string(total.bytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.12))
                                    Capsule()
                                        .fill(tint)
                                        .frame(width: max(4, proxy.size.width * Double(total.bytes) / Double(maxBytes)))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            }
        }
    }

    private func runsCard(_ records: [CleanupRecord]) -> some View {
        let maxBytes = max(records.map(\.bytesRecovered).max() ?? 1, 1)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cleanup log").font(.headline)
                    Spacer()
                    Text("Items went to the Trash unless marked permanent")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                ForEach(records) { record in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(record.paths, id: \.self) { path in
                                HStack(spacing: 6) {
                                    Image(systemName: "trash")
                                        .font(.caption2).foregroundStyle(.tertiary)
                                    Text((path as NSString).abbreviatingWithTildeInPath)
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(record.date.formatted(date: .abbreviated, time: .omitted))
                                    .fontWeight(.medium)
                                Text(record.date.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(width: 96, alignment: .leading)

                            HStack(spacing: 6) {
                                ForEach(record.categoryNames, id: \.self) { name in
                                    let tint = color(forCategoryName: name)
                                    HStack(spacing: 4) {
                                        Circle().fill(tint).frame(width: 6, height: 6)
                                        Text(name).font(.caption2.weight(.medium))
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                                }
                            }

                            Spacer()
                            Text("\(record.itemCount) items" + (record.failedCount > 0 ? " · \(record.failedCount) failed" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                            ProportionalRowBar(fraction: Double(record.bytesRecovered) / Double(maxBytes),
                                               color: .green)
                            Text(ByteFormat.string(record.bytesRecovered))
                                .monospacedDigit().fontWeight(.semibold)
                                .frame(width: 72, alignment: .trailing)
                        }
                    }
                    if record.id != records.last?.id { Divider() }
                }
            }
        }
    }

    private func color(forCategoryName name: String) -> Color {
        if let cat = StorageCategory.allCases.first(where: { $0.displayName == name }) {
            return cat.color
        }
        if let loc = DevLocationCatalog.all.first(where: { $0.name == name }) {
            return loc.category.color
        }
        if let rule = ProjectArtifactRules.all.first(where: { $0.name == name }) {
            return rule.category.color
        }
        if name.localizedCaseInsensitiveContains("simulator") { return StorageCategory.simulators.color }
        if name.localizedCaseInsensitiveContains("duplicate") { return StorageCategory.largeFiles.color }
        return .accentColor
    }
}
