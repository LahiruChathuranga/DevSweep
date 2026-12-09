import WidgetKit
import SwiftUI
import AppIntents
import DevSweepKit

struct RefreshDiskWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Disk Status"
    static let description = IntentDescription("Refreshes live disk space and developer storage snapshot.")

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: DevSweepDiskWidget.widgetKind)
        return .result()
    }
}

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
        if context.isPreview, store.load() == nil {
            completion(DiskWidgetEntry(date: Date(), snapshot: liveSnapshot(fallbackToPlaceholder: true)))
        } else {
            completion(DiskWidgetEntry(date: Date(), snapshot: liveSnapshot(fallbackToPlaceholder: false)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DiskWidgetEntry>) -> Void) {
        let now = Date()
        let entry = DiskWidgetEntry(date: now, snapshot: liveSnapshot(fallbackToPlaceholder: false))
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func liveSnapshot(fallbackToPlaceholder: Bool) -> WidgetSnapshot {
        let base = store.load() ?? (fallbackToPlaceholder ? .placeholder() : WidgetSnapshot(
            volumeName: "Macintosh HD",
            totalBytes: 0,
            availableBytes: 0,
            developmentBytes: 0,
            potentialCleanupBytes: 0,
            reviewRequiredBytes: 0,
            topCategories: [],
            totalRecoveredBytes: 0,
            lastScanDate: nil
        ))
        // Try root "/" first, then fall back to the widget's sandbox home volume (always permitted).
        if let volume = (try? fileSystem.volumeInfo(for: URL(fileURLWithPath: "/")))
            ?? (try? fileSystem.volumeInfo(for: FileManager.default.homeDirectoryForCurrentUser)) {
            return base.withLiveVolume(volume)
        }
        return base
    }
}

struct DevSweepDiskWidget: Widget {
    nonisolated static let widgetKind = "com.devsweep.widget.disk"
    let kind = DevSweepDiskWidget.widgetKind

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
        VStack(spacing: 6) {
            HStack {
                Text("DevSweep")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Circle().fill(tint).frame(width: 7, height: 7)
            }

            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.12), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: snapshot.usedFraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(Int((snapshot.usedFraction * 100).rounded()))%")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("used")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 60, height: 60)

            Spacer(minLength: 0)

            VStack(spacing: 1) {
                Text("\(formatBytes(snapshot.availableBytes)) free")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(snapshot.healthLevel == .healthy ? .primary : tint)
                    .lineLimit(1)
                if snapshot.potentialCleanupBytes > 0 {
                    Text("\(formatBytes(snapshot.potentialCleanupBytes)) safe")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.green)
                        .lineLimit(1)
                } else {
                    Text(snapshot.healthLevel.label)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Medium Widget (Disk Pressure + Top 3 Dev Hogs)

private struct MediumDiskWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let tint = healthColor(snapshot.healthLevel)
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 7, height: 7)
                    Text(snapshot.healthLevel.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                ZStack {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: snapshot.usedFraction)
                        .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int((snapshot.usedFraction * 100).rounded()))%")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("used")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 60, height: 60)

                Spacer(minLength: 0)

                Text("\(formatBytes(snapshot.availableBytes)) free")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
            .frame(width: 96, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("DEV STORAGE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if snapshot.potentialCleanupBytes > 0 {
                        Text("\(formatBytes(snapshot.potentialCleanupBytes)) safe")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.green)
                    }
                    Button(intent: RefreshDiskWidgetIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if snapshot.topCategories.isEmpty {
                    Text("Open DevSweep to scan developer caches.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                } else {
                    let maxBytes = Double(max(snapshot.topCategories.map(\.bytes).max() ?? 1, 1))
                    ForEach(snapshot.topCategories.prefix(3)) { slice in
                        let color = categoryColor(slice.id)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(slice.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(formatBytes(slice.bytes))
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: Double(slice.bytes), total: maxBytes)
                                .progressViewStyle(.linear)
                                .tint(color)
                        }
                    }
                }

                Spacer(minLength: 0)

                if let date = snapshot.lastScanDate {
                    Text("Scanned \(date.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Large Widget (Mini Studio Dashboard)

private struct LargeDiskWidgetView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let tint = healthColor(snapshot.healthLevel)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DevSweep · \(snapshot.volumeName)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("\(formatBytes(snapshot.availableBytes)) free of \(formatBytes(snapshot.totalBytes))")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Spacer()
                Text(snapshot.healthLevel.label)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.16), in: Capsule())
                    .foregroundStyle(tint)
                Button(intent: RefreshDiskWidgetIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }

            ProgressView(value: snapshot.usedFraction, total: 1.0)
                .progressViewStyle(.linear)
                .tint(tint)

            HStack(spacing: 8) {
                metricBox(title: "SAFE", value: formatBytes(snapshot.potentialCleanupBytes), color: .green)
                metricBox(title: "DEV DATA", value: formatBytes(snapshot.developmentBytes), color: .blue)
                metricBox(title: "RECOVERED", value: formatBytes(snapshot.totalRecoveredBytes), color: .purple)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("TOP DEVELOPER CATEGORIES")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
                if snapshot.topCategories.isEmpty {
                    Text("Run a scan in DevSweep to populate your breakdown.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    let maxBytes = Double(max(snapshot.topCategories.map(\.bytes).max() ?? 1, 1))
                    ForEach(snapshot.topCategories.prefix(4)) { slice in
                        let color = categoryColor(slice.id)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(slice.name)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(formatBytes(slice.bytes))
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: Double(slice.bytes), total: maxBytes)
                                .progressViewStyle(.linear)
                                .tint(color)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Link(destination: URL(string: "devsweep://smart-scan")!) {
                    Label("Smart Scan", systemImage: "sparkle.magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                }
                Link(destination: URL(string: "devsweep://xcode")!) {
                    Label("Xcode", systemImage: "hammer")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                Link(destination: URL(string: "devsweep://simulators")!) {
                    Label("Simulators", systemImage: "iphone")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func metricBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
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
