import SwiftUI
import AppKit
import DevSweepKit

struct OverviewView: View {
    @Environment(AppEnvironment.self) private var environment
    var onNavigate: (AppRoute) -> Void = { _ in }
    @State private var breakdownStyle: BreakdownStyle = .sunburst

    enum BreakdownStyle: String, CaseIterable, Identifiable {
        case sunburst = "Sunburst"
        case list = "List"
        var id: String { rawValue }
    }

    var body: some View {
        let model = environment.overview
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(model)
                if let volume = model.volume {
                    HStack(alignment: .top, spacing: 20) {
                        capacityCard(volume: volume, summary: model.summary)
                        reclaimCard(summary: model.summary, model: model)
                    }
                    breakdownCard(summary: model.summary, model: model)
                } else if case .failed(let message) = model.phase {
                    ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
                }
            }
            .padding(28)
        }
        .navigationTitle("Overview")
        .toolbar {
            ToolbarItem {
                Button {
                    model.isScanning ? model.cancel() : model.refresh()
                } label: {
                    Label(model.isScanning ? "Stop" : "Rescan",
                          systemImage: model.isScanning ? "stop.fill" : "arrow.clockwise")
                }
            }
        }
        .task {
            if model.phase == .idle { model.refresh() }
        }
    }

    private func header(_ model: OverviewViewModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Take back your Mac.")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Group {
                if model.isScanning {
                    Text("Scanning development locations… \(model.completedLocations)/\(model.totalLocations)")
                } else if let date = model.lastScanDate {
                    Text("Last scanned \(date.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Read-only scan. Nothing is deleted without your confirmation.")
                }
            }
            .foregroundStyle(.secondary)
            if model.isScanning {
                ProgressView(value: model.progress).padding(.top, 6)
            }
        }
    }

    private func capacityCard(volume: VolumeInfo, summary: StorageSummary) -> some View {
        let total = Double(max(volume.totalBytes, 1))
        return Card {
            HStack(spacing: 28) {
                CapacityRing(usedFraction: Double(volume.usedBytes) / total,
                             devFraction: Double(summary.developmentBytes) / total)
                    .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 10) {
                    Text(volume.name).font(.headline)
                    stat("Capacity", ByteFormat.string(volume.totalBytes))
                    stat("Used", ByteFormat.string(volume.usedBytes))
                    stat("Available", ByteFormat.string(volume.availableBytes))
                    stat("Development", ByteFormat.string(summary.developmentBytes),
                         tint: .accentColor)
                }
            }
        }
    }

    private func reclaimCard(summary: StorageSummary, model: OverviewViewModel) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Potential cleanup").font(.headline).foregroundStyle(.secondary)
                Text(ByteFormat.string(summary.potentialCleanupBytes))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(.smooth, value: summary.potentialCleanupBytes)
                Text("Caches that tools rebuild or re-download automatically.")
                    .font(.callout).foregroundStyle(.secondary)
                if summary.reviewRequiredBytes > 0 {
                    Divider().padding(.vertical, 4)
                    SegmentedBar(segments: [
                        (.accentColor, Double(summary.potentialCleanupBytes)),
                        (.orange, Double(summary.reviewRequiredBytes))
                    ])
                    HStack(spacing: 14) {
                        Label("Safe caches", systemImage: "circle.fill")
                            .font(.caption2).foregroundStyle(Color.accentColor)
                        Label("Needs review", systemImage: "circle.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    stat("Needs your review", ByteFormat.string(summary.reviewRequiredBytes))
                    Text("Archives, simulators, models and Docker data are never counted as safe to remove.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func breakdownCard(summary: StorageSummary, model: OverviewViewModel) -> some View {
        let maxCatBytes = max(summary.categoryTotals.map(\.bytes).max() ?? 1, 1)
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Development storage").font(.headline)
                    Spacer()
                    if !summary.usages.isEmpty {
                        Picker("View", selection: $breakdownStyle) {
                            ForEach(BreakdownStyle.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 170)
                    }
                }
                if summary.usages.isEmpty {
                    Text(model.isScanning ? "Measuring…" : "No development data found in known locations.")
                        .foregroundStyle(.secondary)
                } else {
                    switch breakdownStyle {
                    case .sunburst:
                        StorageSunburstView(summary: summary) { category in
                            if let route = route(for: category) { onNavigate(route) }
                        }
                        .padding(.vertical, 4)
                    case .list:
                        SegmentedBar(segments: summary.categoryTotals.map {
                            ($0.category.color, Double($0.bytes))
                        })
                        ForEach(summary.categoryTotals) { total in
                            categoryRow(total, usages: summary.usages, maxCategoryBytes: maxCatBytes)
                        }
                    }
                    if summary.hasAccessErrors {
                        HStack {
                            Label("Some folders couldn't be fully read, so sizes may be underreported. Full Disk Access can help.",
                                  systemImage: "lock.shield")
                                .font(.caption).foregroundStyle(.orange)
                            Spacer()
                            if environment.settings.fullDiskAccessStatus != .granted {
                                Button("Grant Access…") {
                                    NSWorkspace.shared.open(environment.settings.fullDiskAccessSettingsURL)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
    }

    private func route(for category: StorageCategory) -> AppRoute? {
        switch category {
        case .xcode, .simulators: .xcode
        case .node, .mobile, .python: .developerTools
        case .largeFiles: .largeFiles
        case .docker, .aiModels: nil
        }
    }

    private func categoryRow(_ total: CategoryTotal, usages: [LocationUsage], maxCategoryBytes: Int64) -> some View {
        let items = usages.filter { $0.location.category == total.category }
            .sorted { $0.bytes > $1.bytes }
        let maxItemBytes = max(items.map(\.bytes).max() ?? 1, 1)
        return DisclosureGroup {
            ForEach(items) { item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.location.name)
                        Text(item.location.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ProportionalRowBar(fraction: Double(item.bytes) / Double(maxItemBytes),
                                       color: total.category.color)
                    Text(ByteFormat.string(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 72, alignment: .trailing)
                }
                .padding(.vertical, 2)
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(total.category.color).frame(width: 10, height: 10)
                Text(total.category.displayName)
                Spacer()
                ProportionalRowBar(fraction: Double(total.bytes) / Double(maxCategoryBytes),
                                   color: total.category.color)
                Text(ByteFormat.string(total.bytes)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .trailing)
            }
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color = .primary) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value).monospacedDigit().fontWeight(.medium).foregroundStyle(tint)
        }
        .frame(maxWidth: 260)
    }
}
