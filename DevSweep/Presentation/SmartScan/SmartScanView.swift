import SwiftUI
import AppKit
import DevSweepKit

struct SmartScanView: View {
    @Bindable var model: SmartScanViewModel
    var title = "Smart Scan"
    var introLines: [(symbol: String, text: String)] = [
        ("checkmark.shield", "Only caches that tools rebuild automatically are included."),
        ("lock", "Archives, simulators, Docker and AI models are never offered here."),
        ("folder.badge.minus", "Your project source files are never touched.")
    ]
    @State private var collapsedGroups: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            if model.isXcodeRunning { xcodeBanner }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(model)
                    switch model.phase {
                    case .idle:
                        intro
                    case .done:
                        resultCard(model)
                        if !model.groups.isEmpty {
                            breakdownChart(model)
                            groupList(model)
                        }
                    default:
                        if model.phase == .ready, !model.groups.isEmpty {
                            breakdownChart(model)
                        }
                        groupList(model)
                    }
                }
                .padding(28)
            }
            if model.phase == .ready || model.phase == .cleaning { bottomBar(model) }
        }
        .navigationTitle(title)
        .toolbar {
            if !model.selection.isEmpty {
                ToolbarItem {
                    Button("Clear") { model.clearSelection() }
                        .disabled(model.phase == .cleaning)
                }
            }
            ToolbarItem {
                Button {
                    model.phase == .scanning ? model.cancelScan() : model.startScan()
                } label: {
                    Label(model.phase == .scanning ? "Stop" : "Rescan",
                          systemImage: model.phase == .scanning ? "stop.fill" : "arrow.clockwise")
                }
                .disabled(model.phase == .cleaning)
            }
        }
        .sheet(isPresented: $model.isConfirmationPresented) {
            ConfirmationSheet(model: model)
        }
    }

    private var xcodeBanner: some View {
        Label("Xcode is running. Quit it before cleaning DerivedData.", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .padding(.horizontal, 28).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.12))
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
                ForEach(introLines.indices, id: \.self) { index in
                    Label(introLines[index].text, systemImage: introLines[index].symbol)
                }
                Button("Start Scan") { model.startScan() }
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

    @ViewBuilder
    private func breakdownChart(_ model: SmartScanViewModel) -> some View {
        let entries = model.groups.prefix(6).map { group in
            RankedBarEntry(id: group.id, label: group.location.name,
                           bytes: group.bytes, color: group.location.category.color)
        }
        if entries.count > 1 {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Breakdown by location").font(.headline)
                    RankedBarChart(entries: entries)
                }
            }
        }
    }

    private func groupList(_ model: SmartScanViewModel) -> some View {
        let maxGroupBytes = max(model.groups.map(\.bytes).max() ?? 1, 1)
        return VStack(spacing: 12) {
            ForEach(model.groups) { group in
                let maxItemBytes = max(group.items.map(\.bytes).max() ?? 1, 1)
                let isExpanded = !collapsedGroups.contains(group.id)
                let isSafe = group.location.reclaimClass == .regenerable
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            if group.location.itemMode == .children {
                                Button {
                                    if isExpanded { collapsedGroups.insert(group.id) }
                                    else { collapsedGroups.remove(group.id) }
                                } label: {
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 14)
                                }
                                .buttonStyle(.plain)
                            }
                            Toggle(isOn: Binding(get: { model.isGroupFullySelected(group) },
                                                 set: { model.setGroup(group, selected: $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(group.location.category.color).frame(width: 9, height: 9)
                                    Text(group.location.name).font(.headline)
                                    Text("\(group.items.count) \(group.items.count == 1 ? "item" : "items")")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(isSafe ? "Safe · Trash" : "Review")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background((isSafe ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                                        .foregroundStyle(isSafe ? .green : .orange)
                                }
                            }
                            Spacer()
                            ProportionalRowBar(fraction: Double(group.bytes) / Double(maxGroupBytes),
                                               color: group.location.category.color)
                            Text(ByteFormat.string(group.bytes)).monospacedDigit().fontWeight(.semibold)
                                .frame(width: 72, alignment: .trailing)
                        }
                        if group.location.itemMode == .children, isExpanded {
                            Divider()
                            ForEach(group.items.prefix(50)) { item in
                                itemRow(item, model: model, maxBytes: maxItemBytes,
                                        barColor: group.location.category.color)
                            }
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

    private func itemRow(_ item: CleanupItem, model: SmartScanViewModel, maxBytes: Int64, barColor: Color) -> some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { model.isSelected(item) }, set: { _ in model.toggle(item) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).lineLimit(1).truncationMode(.middle)
                    Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            if item.isProjectArtifact, let date = item.modificationDate,
               let bucket = StalenessBucket.classify(lastActivity: date) {
                let days = max(0, Int(Date().timeIntervalSince(date) / 86_400))
                Text(bucket == .active ? "Active" : "\(days)d idle")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((bucket == .active ? Color.secondary : bucket.color).opacity(0.15), in: Capsule())
                    .foregroundStyle(bucket == .active ? Color.secondary : bucket.color)
            } else if let date = item.modificationDate {
                Text(date.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
            }
            ProportionalRowBar(fraction: Double(item.bytes) / Double(maxBytes), color: barColor)
            Text(ByteFormat.string(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Reveal in Finder")
        }
    }

    private func bottomBar(_ model: SmartScanViewModel) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.selection.isEmpty
                     ? "0 items · 0 B selected of \(ByteFormat.string(model.totalBytes))"
                     : "\(model.selectedItems.count) items · \(ByteFormat.string(model.selectedBytes)) selected of \(ByteFormat.string(model.totalBytes))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(model.selection.isEmpty ? .secondary : .primary)
                SelectionImpactBar(selectedBytes: model.selectedBytes, totalBytes: model.totalBytes, tint: .green)
            }
            Spacer()
            if model.phase == .cleaning {
                ProgressView().controlSize(.small)
            } else {
                Button("Review & Clean…") { model.requestCleanup() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.selection.isEmpty)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Lists exactly what will be removed. The only way to start a cleanup.
struct ConfirmationSheet: View {
    var model: SmartScanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.secondary.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: "trash")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Move \(model.selectedItems.count) items to the Trash?")
                        .font(.title3.weight(.semibold))
                    Text("\(ByteFormat.string(model.selectedBytes)) will be freed when you empty the Trash.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(model.confirmationWarnings, id: \.self) { warning in
                WarningBanner(title: "Warning:", detail: warning)
            }

            VStack(spacing: 0) {
                HStack {
                    CardEyebrow("\(model.selectedItems.count) items")
                    Spacer()
                    CardEyebrow("Size")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.08))
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.selectedItems) { item in
                            HStack(spacing: 10) {
                                Circle().fill(item.category.color).frame(width: 7, height: 7)
                                Text(abbreviated(item.url))
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(ByteFormat.string(item.bytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                } label: { Image(systemName: "magnifyingglass").font(.caption) }
                                    .buttonStyle(.borderless)
                                    .help("Reveal in Finder")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            if item.id != model.selectedItems.last?.id { Divider() }
                        }
                    }
                }
                .frame(minHeight: 190, maxHeight: 260)
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                Text("You can restore anything from the Trash with Put Back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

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
        .frame(width: 580)
    }

    private func abbreviated(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
