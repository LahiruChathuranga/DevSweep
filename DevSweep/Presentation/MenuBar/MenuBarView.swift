import SwiftUI
import AppKit
import DevSweepKit

struct MenuBarView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    private var snapshot: WidgetSnapshot {
        environment.currentWidgetSnapshot()
    }

    private var healthColor: Color {
        switch snapshot.healthLevel {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("DevSweep", systemImage: "internaldrive")
                    .font(.headline)
                Spacer()
                Text(snapshot.healthLevel.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(healthColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(healthColor)
            }

            // Disk capacity meter
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(snapshot.volumeName)
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(ByteFormat.string(snapshot.availableBytes)) free")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(snapshot.healthLevel == .healthy ? .primary : healthColor)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(healthColor)
                            .frame(width: max(4, proxy.size.width * snapshot.usedFraction))
                    }
                }
                .frame(height: 6)
                HStack {
                    Text("\(Int((snapshot.usedFraction * 100).rounded()))% used of \(ByteFormat.string(snapshot.totalBytes))")
                        .font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if snapshot.developmentBytes > 0 {
                        Text("\(ByteFormat.string(snapshot.developmentBytes)) dev")
                            .font(.caption2.monospacedDigit()).foregroundStyle(Color.accentColor)
                    }
                }
            }

            if snapshot.potentialCleanupBytes > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ByteFormat.string(snapshot.potentialCleanupBytes)) safe to clean")
                            .font(.callout.weight(.semibold).monospacedDigit())
                        Text("Regenerable caches · Trash recoverable")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Clean…") {
                        openMain(route: .smartScan, autoStartSmartScan: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }

            if !snapshot.topCategories.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("TOP DEVELOPER STORAGE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    ForEach(snapshot.topCategories.prefix(3)) { slice in
                        HStack {
                            Circle()
                                .fill(StorageCategory(rawValue: slice.id)?.color ?? .accentColor)
                                .frame(width: 7, height: 7)
                            Text(slice.name).font(.caption)
                            Spacer()
                            Text(ByteFormat.string(slice.bytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button {
                    openMain(route: .overview, autoStartSmartScan: false)
                } label: {
                    Text("Open DevSweep")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    environment.overview.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(environment.overview.isScanning)
                .help("Rescan disk")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }
        }
        .padding(14)
        .frame(width: 300)
        .task {
            if environment.overview.phase == .idle {
                environment.overview.refresh()
            } else {
                environment.overview.refreshVolumeOnly()
            }
        }
    }

    private func openMain(route: AppRoute, autoStartSmartScan: Bool) {
        environment.selectedRoute = route
        if autoStartSmartScan, environment.smartScan.phase == .idle {
            environment.smartScan.startScan()
        }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
