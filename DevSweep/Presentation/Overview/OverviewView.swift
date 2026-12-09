import SwiftUI
import AppKit
import DevSweepKit

struct OverviewView: View {
    @Environment(AppEnvironment.self) private var environment
    var onNavigate: (AppRoute) -> Void = { _ in }
    var onSelectCategory: (StorageCategory) -> Void = { _ in }
    @State private var breakdownStyle: BreakdownStyle = .sunburst

    enum BreakdownStyle: String, CaseIterable, Identifiable {
        case sunburst = "Sunburst"
        case list = "List"
        var id: String { rawValue }
    }

    var body: some View {
        let model = environment.overview
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Overview",
                dotColor: model.isScanning ? .accentColor : .green,
                badge: model.summary.developmentBytes > 0 ? ByteFormat.string(model.summary.developmentBytes) : nil
            ) {
                if let date = model.lastScanDate {
                    Text("Scanned \(date.formatted(.relative(presentation: .named)))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(model)
                    if let volume = model.volume {
                        HStack(alignment: .top, spacing: 16) {
                            capacityCard(volume: volume, summary: model.summary)
                            reclaimCard(summary: model.summary)
                        }
                        breakdownCard(volume: volume, summary: model.summary, model: model)
                        if model.summary.hasAccessErrors || environment.settings.fullDiskAccessStatus == .denied {
                            accessBanner
                        }
                    } else if case .failed(let message) = model.phase {
                        ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
                    }
                }
                .padding(22)
            }
        }
        .task {
            if model.phase == .idle { model.refresh() }
        }
    }

    private func header(_ model: OverviewViewModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Take back your Mac.")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Group {
                if model.isScanning {
                    Text("Scanning development locations… \(model.completedLocations)/\(model.totalLocations)")
                } else if model.summary.developmentBytes > 0 {
                    Text("\(ByteFormat.string(model.summary.developmentBytes)) of this disk is developer data. \(ByteFormat.string(model.summary.potentialCleanupBytes)) of it can be cleared right now — your tools rebuild it on demand.")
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
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CardEyebrow("Disk Capacity")
                    Spacer()
                    Text(volume.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    CapacityRing(usedFraction: Double(volume.usedBytes) / total,
                                 devFraction: Double(summary.developmentBytes) / total)
                        .frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 8) {
                        statRow("Total", ByteFormat.string(volume.totalBytes), dot: nil)
                        statRow("Used", ByteFormat.string(volume.usedBytes), dot: .secondary)
                        statRow("Available", ByteFormat.string(volume.availableBytes), dot: .secondary.opacity(0.45))
                        HStack {
                            Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                            Text("Development").fontWeight(.medium).foregroundStyle(Color.accentColor)
                            Spacer(minLength: 12)
                            Text(ByteFormat.string(summary.developmentBytes))
                                .monospacedDigit().fontWeight(.semibold)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func reclaimCard(summary: StorageSummary) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardEyebrow("Potential Cleanup")
                    Spacer()
                    if summary.potentialCleanupBytes > 0 {
                        Button {
                            onNavigate(.smartScan)
                        } label: {
                            Text("Review in Smart Scan ›")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                                .padding(.vertical, 3)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(ByteFormat.string(summary.potentialCleanupBytes))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.smooth, value: summary.potentialCleanupBytes)
                Text("Caches that tools rebuild automatically")
                    .font(.callout).foregroundStyle(.secondary)

                if summary.potentialCleanupBytes > 0 || summary.reviewRequiredBytes > 0 {
                    SegmentedBar(segments: [
                        (.green, Double(summary.potentialCleanupBytes)),
                        (.orange, Double(summary.reviewRequiredBytes))
                    ])
                    .padding(.top, 2)

                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Circle().fill(.green).frame(width: 7, height: 7)
                                Text("Safe caches").font(.caption.weight(.medium))
                                Spacer()
                                Text(ByteFormat.string(summary.potentialCleanupBytes))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                            }
                            Text("Moved to Trash, rebuilt on next build")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Circle().fill(.orange).frame(width: 7, height: 7)
                                Text("Needs review").font(.caption.weight(.medium))
                                Spacer()
                                Text(ByteFormat.string(summary.reviewRequiredBytes))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                            }
                            Text("Archives, Simulators, Docker, AI models")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func breakdownCard(volume: VolumeInfo, summary: StorageSummary, model: OverviewViewModel) -> some View {
        let maxCatBytes = max(summary.categoryTotals.map(\.bytes).max() ?? 1, 1)
        let activeLocations = summary.usages.filter { $0.bytes > 0 }.count
        return Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Development storage").font(.headline)
                        if !summary.usages.isEmpty {
                            Text("\(ByteFormat.string(summary.developmentBytes)) across \(activeLocations) locations · hover a slice, click a category to open its cleaner")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !summary.usages.isEmpty {
                        Picker("View", selection: $breakdownStyle) {
                            ForEach(BreakdownStyle.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 160)
                    }
                }
                if summary.usages.isEmpty {
                    Text(model.isScanning ? "Measuring…" : "No development data found in known locations.")
                        .foregroundStyle(.secondary)
                } else {
                    switch breakdownStyle {
                    case .sunburst:
                        ZStack {
                            DotGridBackground()
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            StorageSunburstView(summary: summary, totalDiskBytes: volume.totalBytes) { category in
                                onSelectCategory(category)
                            }
                            .padding(12)
                        }
                    case .list:
                        SegmentedBar(segments: summary.categoryTotals.map {
                            ($0.category.color, Double($0.bytes))
                        })
                        ForEach(summary.categoryTotals) { total in
                            categoryRow(total, usages: summary.usages, maxCategoryBytes: maxCatBytes)
                        }
                    }
                }
            }
        }
    }

    private var accessBanner: some View {
        WarningBanner(
            symbol: "lock.shield",
            title: "Some folders are hidden from DevSweep.",
            detail: "Grant Full Disk Access to include protected locations like ~/Library/Containers and Docker data."
        ) {
            Button("Grant Access…") {
                NSWorkspace.shared.open(environment.settings.fullDiskAccessSettingsURL)
            }
            .controlSize(.small)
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

    private func statRow(_ label: String, _ value: String, dot: Color?) -> some View {
        HStack(spacing: 6) {
            if let dot {
                Circle().fill(dot).frame(width: 6, height: 6)
            }
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .font(.callout)
        .padding(.horizontal, 4)
    }
}
