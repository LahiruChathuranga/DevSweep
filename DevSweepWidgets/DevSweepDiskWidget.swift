import WidgetKit
import SwiftUI
import DevSweepKit

struct DiskWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct DiskWidgetProvider: TimelineProvider {
    private let store = WidgetSnapshotStore()
    private let fileSystem = LocalFileSystemService()

    func placeholder(in context: Context) -> DiskWidgetEntry {
        DiskWidgetEntry(date: Date(), snapshot: .placeholder())
    }

    func getSnapshot(in context: Context, completion: @escaping (DiskWidgetEntry) -> Void) {
        completion(DiskWidgetEntry(date: Date(), snapshot: liveSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DiskWidgetEntry>) -> Void) {
        let now = Date()
        let entry = DiskWidgetEntry(date: now, snapshot: liveSnapshot())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func liveSnapshot() -> WidgetSnapshot {
        let base = store.load() ?? WidgetSnapshot(
            volumeName: "Macintosh HD",
            totalBytes: 0,
            availableBytes: 0,
            developmentBytes: 0,
            potentialCleanupBytes: 0,
            reviewRequiredBytes: 0,
            topCategories: [],
            totalRecoveredBytes: 0,
            lastScanDate: nil
        )
        if let volume = try? fileSystem.volumeInfo(for: URL(fileURLWithPath: "/")) {
            return base.withLiveVolume(volume)
        }
        return base
    }
}

struct DevSweepDiskWidget: Widget {
    let kind = "com.devsweep.widget.disk"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DiskWidgetProvider()) { entry in
            DiskWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("DevSweep Disk Monitor")
        .description("Track free SSD space, low-disk warnings, and reclaimable developer caches.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DiskWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DiskWidgetEntry

    var body: some View {
        switch family {
        case .systemSmall:
            SmallDiskWidgetView(snapshot: entry.snapshot)
                .widgetURL(URL(string: "devsweep://smart-scan"))
        case .systemMedium:
            MediumDiskWidgetView(snapshot: entry.snapshot)
                .widgetURL(URL(string: "devsweep://overview"))
        default:
            LargeDiskWidgetView(snapshot: entry.snapshot)
                .widgetURL(URL(string: "devsweep://overview"))
        }
    }
}

// MARK: - Small Widget (Disk Pressure Ring)

private struct SmallDiskWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let tint = healthColor(snapshot.healthLevel)
        VStack(spacing: 8) {
            HStack {
                Text("DevSweep")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Circle().fill(tint).frame(width: 7, height: 7)
            }

            ZStack {
                Circle().stroke(.quaternary, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: snapshot.usedFraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text("\(Int((snapshot.usedFraction * 100).rounded()))%")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                    Text("used")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 72, height: 72)

            VStack(spacing: 2) {
                Text("\(formatBytes(snapshot.availableBytes)) free")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(snapshot.healthLevel == .healthy ? .primary : tint)
                if snapshot.potentialCleanupBytes > 0 {
                    Text("\(formatBytes(snapshot.potentialCleanupBytes)) safe")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.green)
                } else {
                    Text(snapshot.healthLevel.label)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(4)
    }
}

// MARK: - Medium Widget (Disk Pressure + Top 3 Dev Hogs)

private struct MediumDiskWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let tint = healthColor(snapshot.healthLevel)
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    Text(snapshot.healthLevel.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                }
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: snapshot.usedFraction)
                        .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int((snapshot.usedFraction * 100).rounded()))%")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .monospacedDigit()
                        Text("used")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 68, height: 68)
                Text("\(formatBytes(snapshot.availableBytes)) free")
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
            .frame(width: 98, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("DEV STORAGE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if snapshot.potentialCleanupBytes > 0 {
                        Text("\(formatBytes(snapshot.potentialCleanupBytes)) safe")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.green)
                    }
                }

                if snapshot.topCategories.isEmpty {
                    Text("Open DevSweep to scan developer caches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                } else {
                    let maxBytes = max(snapshot.topCategories.map(\.bytes).max() ?? 1, 1)
                    ForEach(snapshot.topCategories.prefix(3)) { slice in
                        let color = categoryColor(slice.id)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(slice.name).font(.caption2.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text(formatBytes(slice.bytes))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(color.opacity(0.85))
                                        .frame(width: max(4, proxy.size.width * Double(slice.bytes) / Double(maxBytes)))
                                }
                            }
                            .frame(height: 4)
                        }
                    }
                }

                Spacer(minLength: 0)
                if let date = snapshot.lastScanDate {
                    Text("Scanned \(date.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(4)
    }
}

// MARK: - Large Widget (Mini Studio Dashboard)

private struct LargeDiskWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let tint = healthColor(snapshot.healthLevel)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DevSweep · \(snapshot.volumeName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(formatBytes(snapshot.availableBytes)) free of \(formatBytes(snapshot.totalBytes))")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                }
                Spacer()
                Text(snapshot.healthLevel.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.16), in: Capsule())
                    .foregroundStyle(tint)
            }

            // Disk bar
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(6, proxy.size.width * snapshot.usedFraction))
                }
            }
            .frame(height: 8)

            HStack(spacing: 10) {
                metricBox(title: "SAFE TO CLEAN", value: formatBytes(snapshot.potentialCleanupBytes), color: .green)
                metricBox(title: "DEV STORAGE", value: formatBytes(snapshot.developmentBytes), color: .blue)
                metricBox(title: "RECOVERED", value: formatBytes(snapshot.totalRecoveredBytes), color: .purple)
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text("TOP DEVELOPER CATEGORIES")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                if snapshot.topCategories.isEmpty {
                    Text("Run a scan in DevSweep to populate your breakdown.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    let maxBytes = max(snapshot.topCategories.map(\.bytes).max() ?? 1, 1)
                    ForEach(snapshot.topCategories.prefix(5)) { slice in
                        let color = categoryColor(slice.id)
                        HStack(spacing: 8) {
                            Circle().fill(color).frame(width: 7, height: 7)
                            Text(slice.name).font(.caption).lineLimit(1)
                            Spacer()
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    Capsule()
                                        .fill(color)
                                        .frame(width: max(4, proxy.size.width * Double(slice.bytes) / Double(maxBytes)))
                                }
                            }
                            .frame(width: 64, height: 5)
                            Text(formatBytes(slice.bytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .trailing)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Link(destination: URL(string: "devsweep://smart-scan")!) {
                    Label("Smart Scan", systemImage: "sparkle.magnifyingglass")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                }
                Link(destination: URL(string: "devsweep://xcode")!) {
                    Label("Xcode", systemImage: "hammer")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Link(destination: URL(string: "devsweep://simulators")!) {
                    Label("Simulators", systemImage: "iphone")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Spacer()
            }
        }
        .padding(4)
    }

    private func metricBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.callout, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Helpers

private func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

private func healthColor(_ level: DiskHealthLevel) -> Color {
    switch level {
    case .healthy: .blue
    case .warning: .orange
    case .critical: .red
    }
}

private func categoryColor(_ id: String) -> Color {
    switch StorageCategory(rawValue: id) {
    case .xcode: .blue
    case .simulators: .cyan
    case .node: .green
    case .mobile: .orange
    case .python: .yellow
    case .docker: .indigo
    case .aiModels: .pink
    case .largeFiles: .purple
    case nil: .accentColor
    }
}
