import SwiftUI
import AppKit
import DevSweepKit

struct SmartScanView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var model = environment.smartScan
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(model)
                    switch model.phase {
                    case .idle:
                        intro
                    case .done:
                        resultCard(model)
                        if !model.groups.isEmpty { groupList(model) }
                    default:
                        groupList(model)
                    }
                }
                .padding(28)
            }
            if model.phase == .ready || model.phase == .cleaning { bottomBar(model) }
        }
        .navigationTitle("Smart Scan")
        .toolbar {
            ToolbarItem {
                Button {
                    model.phase == .scanning ? model.cancelScan() : model.startScan()
                } label: {
                    Label(model.phase == .scanning ? "Stop" : "Scan",
                          systemImage: model.phase == .scanning ? "stop.fill" : "sparkle.magnifyingglass")
                }
                .disabled(model.phase == .cleaning)
            }
        }
        .sheet(isPresented: $model.isConfirmationPresented) {
            ConfirmationSheet(model: model)
        }
    }

    private func header(_ model: SmartScanViewModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title(model)).font(.system(size: 30, weight: .bold, design: .rounded))
            Text(subtitle(model)).foregroundStyle(.secondary)
            if model.phase == .scanning { ProgressView(value: model.progress).padding(.top, 6) }
        }
    }

    private func title(_ model: SmartScanViewModel) -> String {
        switch model.phase {
        case .idle: "Find what's safe to clear."
        case .scanning: "Scanning…"
        case .ready: model.groups.isEmpty ? "Nothing to clean." : "\(ByteFormat.string(model.totalBytes)) can be cleared."
        case .cleaning: "Moving to Trash…"
        case .done: "Done."
        }
    }

    private func subtitle(_ model: SmartScanViewModel) -> String {
        switch model.phase {
        case .idle: "Smart Scan only looks. Nothing is removed until you review and confirm."
        case .scanning: "\(model.completedLocations) of \(model.totalLocations) locations checked"
        case .ready: model.groups.isEmpty ? "No regenerable caches were found." : "Choose what to remove. Items go to the Trash, so you can put them back."
        case .cleaning: "\(model.cleanupProgress.done) of \(model.cleanupProgress.total)"
        case .done: "Removed items are in the Trash until you empty it."
        }
    }

    private var intro: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Only caches that tools rebuild automatically are included.", systemImage: "checkmark.shield")
                Label("Archives, simulators, Docker and AI models are never offered here.", systemImage: "lock")
                Label("Your project source files are never touched.", systemImage: "folder.badge.minus")
                Button("Start Scan") { environment.smartScan.startScan() }
                    .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            }
        }
    }

    private func resultCard(_ model: SmartScanViewModel) -> some View {
        Card {
            if let report = model.lastReport {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(ByteFormat.string(report.bytesRecovered)) moved to Trash")
                        .font(.title2.weight(.semibold))
                    Text("\(report.trashedCount) items")
                    if report.failedCount + report.rejectedCount > 0 {
                        Label("\(report.failedCount + report.rejectedCount) items were skipped or failed and were left untouched.",
                              systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if let message = model.historyError {
                        Label(message, systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
                    }
                    Button("Continue") { model.dismissResult() }.padding(.top, 4)
                }
            }
        }
    }

    private func groupList(_ model: SmartScanViewModel) -> some View {
        VStack(spacing: 14) {
            ForEach(model.groups) { group in
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Toggle(isOn: Binding(get: { model.isGroupFullySelected(group) },
                                                 set: { model.setGroup(group, selected: $0) })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Circle().fill(group.location.category.color).frame(width: 10, height: 10)
                                        Text(group.location.name).font(.headline)
                                    }
                                    Text(group.location.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(ByteFormat.string(group.bytes)).monospacedDigit().fontWeight(.medium)
                        }
                        if group.location.itemMode == .children {
                            Divider()
                            ForEach(group.items.prefix(50)) { item in itemRow(item, model: model) }
                            if group.items.count > 50 {
                                Text("+ \(group.items.count - 50) smaller items (select the group to include them)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .disabled(model.phase == .cleaning)
    }

    private func itemRow(_ item: CleanupItem, model: SmartScanViewModel) -> some View {
        HStack {
            Toggle(isOn: Binding(get: { model.isSelected(item) }, set: { _ in model.toggle(item) })) {
                Text(item.displayName).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let date = item.modificationDate {
                Text(date.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
            }
            Text(ByteFormat.string(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Reveal in Finder")
        }
    }

    private func bottomBar(_ model: SmartScanViewModel) -> some View {
        HStack {
            Text(model.selection.isEmpty ? "Nothing selected"
                 : "\(model.selectedItems.count) items · \(ByteFormat.string(model.selectedBytes))")
                .foregroundStyle(.secondary)
            Spacer()
            if model.phase == .cleaning {
                ProgressView().controlSize(.small)
            } else {
                Button("Review & Clean…") { model.requestCleanup() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.selection.isEmpty)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 14)
        .background(.bar)
    }
}

/// Lists exactly what will be removed. The only way to start a cleanup.
struct ConfirmationSheet: View {
    let model: SmartScanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Move \(model.selectedItems.count) items to the Trash?")
                .font(.title2.weight(.semibold))
            Text("\(ByteFormat.string(model.selectedBytes)) will be freed once the Trash is emptied. You can restore anything from the Trash with Put Back.")
                .foregroundStyle(.secondary)
            List(model.selectedItems) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.locationName) · \(item.displayName)").lineLimit(1)
                        Text(abbreviated(item.url)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(ByteFormat.string(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless)
                }
            }
            .frame(minHeight: 220)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelConfirmation() }
                    .keyboardShortcut(.cancelAction)
                Button("Move to Trash") { Task { await model.confirmCleanup() } }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
        }
        .padding(24)
        .frame(width: 600)
    }

    private func abbreviated(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
