import SwiftUI
import DevSweepKit

struct SimulatorsView: View {
    @Bindable var model: SimulatorsViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch model.phase {
                    case .idle, .loading:
                        ProgressView("Reading simulators…").frame(maxWidth: .infinity).padding(.top, 60)
                    case .failed(let message):
                        ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
                    case .ready, .deleting, .done:
                        if model.phase == .done { resultCard }
                        devicesCard
                        runtimesCard
                    }
                }
                .padding(28)
            }
            if model.phase == .ready || model.phase == .deleting || model.phase == .done { bottomBar }
        }
        .task { if model.phase == .idle { await model.load() } }
        .sheet(isPresented: $model.isConfirmationPresented) {
            SimulatorConfirmationSheet(model: model)
        }
    }

    private var resultCard: some View {
        Card {
            if let report = model.lastReport {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(ByteFormat.string(report.bytesRecovered)) deleted").font(.title2.weight(.semibold))
                    Text("\(report.removedCount) simulators permanently deleted")
                    if report.failedCount + report.rejectedCount > 0 {
                        Label("\(report.failedCount + report.rejectedCount) simulators were skipped or failed and were left untouched.",
                              systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if let message = model.historyError {
                        Label(message, systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
                    }
                    Button("Continue") { model.dismissResult() }
                }
            }
        }
    }

    private var devicesCard: some View {
        Card {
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
                Label("Deleting a simulator removes its apps and data permanently. It cannot be restored from the Trash.",
                      systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                Divider()
                ForEach(model.devices) { device in row(device) }
            }
        }
        .disabled(model.phase == .deleting)
    }

    private func row(_ device: SimulatorDevice) -> some View {
        HStack {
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
            Text(ByteFormat.string(device.bytes)).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }

    private var runtimesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Installed runtimes").font(.headline)
                if let message = model.runtimeError {
                    Text(message).foregroundStyle(.secondary)
                } else if model.runtimes.isEmpty {
                    Text("No downloaded runtimes found.").foregroundStyle(.secondary)
                } else {
                    Text("\(ByteFormat.string(model.runtimeBytes)) in total. Shown for information; remove them in Xcode ▸ Settings ▸ Components.")
                        .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    ForEach(model.runtimes) { runtime in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(runtime.displayName)
                                Text("Version \(runtime.version) (\(runtime.build))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let date = runtime.lastUsedAt {
                                Text("Used " + date.formatted(.relative(presentation: .named)))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(ByteFormat.string(runtime.sizeBytes)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Text(model.selection.isEmpty ? "Nothing selected"
                 : "\(model.selectedDevices.count) simulators · \(ByteFormat.string(model.selectedBytes))")
                .foregroundStyle(.secondary)
            Spacer()
            if model.phase == .deleting {
                ProgressView().controlSize(.small)
            } else {
                Button("Review & Delete…") { model.requestDelete() }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(model.selection.isEmpty)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 14)
        .background(.bar)
    }
}

struct SimulatorConfirmationSheet: View {
    var model: SimulatorsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Permanently delete \(model.selectedDevices.count) simulators?")
                .font(.title2.weight(.semibold))
            Text("\(ByteFormat.string(model.selectedBytes)) will be freed. Their installed apps, data and settings are removed and cannot be recovered from the Trash.")
                .foregroundStyle(.secondary)
            List(model.selectedDevices) { device in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name)
                        Text(device.runtimeName).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(ByteFormat.string(device.bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 200)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelConfirmation() }.keyboardShortcut(.cancelAction)
                Button("Delete Permanently") { Task { await model.confirmDelete() } }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}
