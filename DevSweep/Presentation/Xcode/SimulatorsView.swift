import SwiftUI
import AppKit
import DevSweepKit

struct SimulatorsView: View {
    @Bindable var model: SimulatorsViewModel
    @State private var isSimulatorAppRunning = false

    private func refreshSimulatorAppStatus() {
        isSimulatorAppRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == DevAppCatalog.simulator.bundleIdentifier
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch model.phase {
                    case .idle, .loading:
                        ProgressView("Reading simulators…").frame(maxWidth: .infinity).padding(.top, 60)
                    case .failed(let message):
                        ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
                    case .deleting:
                        CleaningProgressCard(
                            title: "Deleting selected simulators via simctl…",
                            done: 0,
                            total: max(1, model.totalSelectedCount),
                            currentItemName: model.selectedRuntimes.first?.displayName ?? model.selectedDevices.first?.name,
                            totalBytes: model.totalSelectedBytes,
                            tint: .red,
                            indeterminate: true
                        )
                    case .ready, .done:
                        if model.phase == .done { resultCard }
                        if isSimulatorAppRunning {
                            WarningBanner(
                                title: "Simulator is running.",
                                detail: "Quit Simulator.app before deleting devices or runtimes so active simulators can shut down cleanly."
                            )
                        }
                        storageSummaryCard
                        WarningBanner(
                            title: "Simulator deletion is permanent.",
                            detail: "DevSweep removes simulators with xcrun simctl delete — they can't be restored from the Trash."
                        )
                        runtimesCard
                        devicesCard
                    }
                }
                .padding(28)
            }
            if model.phase == .ready || model.phase == .deleting || model.phase == .done { bottomBar }
        }
        .task {
            refreshSimulatorAppStatus()
            if model.phase == .idle { await model.load() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshSimulatorAppStatus()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshSimulatorAppStatus()
        }
        .sheet(isPresented: $model.isConfirmationPresented) {
            SimulatorConfirmationSheet(model: model)
        }
    }

    @ViewBuilder
    private var resultCard: some View {
        if let report = model.lastReport {
            CleanupSuccessCard(
                bytesRecovered: report.bytesRecovered,
                itemCount: report.removedCount,
                verb: "permanently deleted",
                subtitle: "Removed via xcrun simctl.",
                skippedCount: report.failedCount + report.rejectedCount,
                historyError: model.historyError,
                onContinue: { model.dismissResult() }
            )
        }
    }

    @ViewBuilder
    private var storageSummaryCard: some View {
        if model.totalDeviceBytes > 0 || model.runtimeBytes > 0 {
            let unavailableBytes = model.unavailableDevices.reduce(Int64(0)) { $0 + $1.bytes }
            let availableBytes = max(0, model.totalDeviceBytes - unavailableBytes)
            let entries: [RankedBarEntry] = [
                RankedBarEntry(id: "runtimes", label: "Installed Runtimes", bytes: model.runtimeBytes, color: .indigo),
                RankedBarEntry(id: "devices-avail", label: "Available Devices", bytes: availableBytes, color: .cyan),
                RankedBarEntry(id: "devices-unavail", label: "Unavailable Devices", bytes: unavailableBytes, color: .orange)
            ].filter { $0.bytes > 0 }
            if !entries.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Simulator storage overview").font(.headline)
                        RankedBarChart(entries: entries)
                    }
                }
            }
        }
    }

    private var devicesCard: some View {
        let maxBytes = max(model.devices.map(\.bytes).max() ?? 1, 1)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Simulator devices").font(.headline)
                        Text("\(model.devices.count) devices · \(ByteFormat.string(model.totalDeviceBytes))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !model.unavailableDevices.isEmpty {
                        Button("Select \(model.unavailableDevices.count) unavailable") { model.selectUnavailable() }
                    }
                }
                Label("Devices marked Unavailable have missing runtimes and are usually safe to remove.",
                      systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                Divider()
                ForEach(model.devices) { device in row(device, maxBytes: maxBytes) }
            }
        }
        .disabled(model.phase == .deleting)
    }

    private func row(_ device: SimulatorDevice, maxBytes: Int64) -> some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { model.isSelected(device) }, set: { _ in model.toggle(device) })) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(device.name)
                        if device.isInUse { tag("In use", .green) }
                        if !device.isAvailable { tag("Unavailable", .orange) }
                    }
                    Text(device.runtimeName.isEmpty ? device.runtimeIdentifier : device.runtimeName)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!model.isSelectable(device))
            Spacer()
            if let date = device.lastUsedAt {
                Text("Used " + date.formatted(.relative(presentation: .named)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ProportionalRowBar(fraction: Double(device.bytes) / Double(maxBytes),
                               color: device.isAvailable ? .cyan : .orange)
            Text(ByteFormat.string(device.bytes)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }

    private var runtimesCard: some View {
        let columns = [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)]
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Installed runtimes · \(model.runtimes.count)").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if !model.deletableRuntimes.isEmpty {
                        Button("Select \(model.deletableRuntimes.count) deletable") {
                            model.selectDeletableRuntimes()
                        }
                        .controlSize(.small)
                    }
                }
                Text("Simulator OS images used by Xcode to run virtual iOS, watchOS, tvOS, and visionOS devices. Removing a runtime deletes its devices; you can re-download it in Xcode anytime.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                if let message = model.runtimeError {
                    Text(message).foregroundStyle(.secondary)
                } else if model.runtimes.isEmpty {
                    Text("No downloaded runtimes found.").foregroundStyle(.secondary)
                } else {
                    Divider()
                    let maxRuntimeBytes = max(model.runtimes.map(\.sizeBytes).max() ?? 1, 1)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                        ForEach(model.runtimes) { runtime in
                            HStack(spacing: 8) {
                                Toggle(isOn: Binding(
                                    get: { model.isRuntimeSelected(runtime) },
                                    set: { _ in model.toggleRuntime(runtime) }
                                )) {
                                    HStack(spacing: 6) {
                                        Text(runtime.displayName)
                                            .font(.callout.weight(.medium))
                                            .lineLimit(1)
                                        if !runtime.deletable {
                                            tag("Protected", .secondary)
                                        }
                                    }
                                }
                                .disabled(!model.isRuntimeSelectable(runtime))
                                Spacer(minLength: 4)
                                ProportionalRowBar(fraction: Double(runtime.sizeBytes) / Double(maxRuntimeBytes),
                                                   color: .cyan)
                                Text(ByteFormat.string(runtime.sizeBytes))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .disabled(model.phase == .deleting)
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            SelectionImpactBar(selectedBytes: model.totalSelectedBytes,
                               totalBytes: model.totalDeviceBytes + model.runtimeBytes, tint: .red)
            Text(!model.hasSelection
                 ? "0 items · 0 B selected · permanent, not moved to Trash"
                 : "\(model.totalSelectedCount) items · \(ByteFormat.string(model.totalSelectedBytes)) selected · permanent")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            if model.hasSelection, model.phase != .deleting {
                Button("Clear") { model.clearSelection() }
            }
            if model.phase == .deleting {
                ProgressView().controlSize(.small)
            } else {
                Button("Delete Selected…") { model.requestDelete() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!model.hasSelection)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct SimulatorConfirmationSheet: View {
    var model: SimulatorsViewModel
    @State private var acknowledgedPermanent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Permanently delete \(model.totalSelectedCount) simulator items?")
                .font(.title3.weight(.semibold))
            Text("\(ByteFormat.string(model.totalSelectedBytes)) will be freed. Deleted simulators and runtimes cannot be recovered from the Trash.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if !model.selectedRuntimes.isEmpty {
                WarningBanner(
                    title: "Runtimes selected:",
                    detail: "Removing a runtime also deletes any simulator devices that depend on it. You can re-download runtimes later in Xcode."
                )
            }
            List {
                if !model.selectedRuntimes.isEmpty {
                    Section("Runtimes (\(model.selectedRuntimes.count))") {
                        ForEach(model.selectedRuntimes) { runtime in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(runtime.displayName).font(.system(size: 13, weight: .medium))
                                    Text("Build \(runtime.build) · \(runtime.identifier)")
                                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteFormat.string(runtime.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !model.selectedDevices.isEmpty {
                    Section("Devices (\(model.selectedDevices.count))") {
                        ForEach(model.selectedDevices) { device in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name).font(.system(size: 13, weight: .medium))
                                    Text("\(device.runtimeName) · \((device.directory.path as NSString).abbreviatingWithTildeInPath)")
                                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text(ByteFormat.string(device.bytes)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(minHeight: 200)

            Toggle("I understand deleted simulators and runtimes cannot be restored from the Trash.",
                   isOn: $acknowledgedPermanent)
                .font(.system(size: 12.5))

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelConfirmation() }.keyboardShortcut(.cancelAction)
                Button("Delete Permanently") { Task { await model.confirmDelete() } }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!acknowledgedPermanent)
            }
        }
        .padding(24)
        .frame(width: 600)
    }
}
