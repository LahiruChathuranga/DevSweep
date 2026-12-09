import SwiftUI
import AppKit
import DevSweepKit

struct SmartScanView: View {
    @Bindable var model: SmartScanViewModel
    var title = "Smart Scan"
    var showPaneHeader = true
    var introLines: [(symbol: String, text: String)] = [
        ("checkmark.shield", "Only caches that tools rebuild automatically are included."),
        ("lock", "Archives, simulators, Docker and AI models are never offered here."),
        ("folder.badge.minus", "Your project source files are never touched.")
    ]
    @State private var collapsedGroups: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            if showPaneHeader {
                StudioPaneHeader(
                    title,
                    dotColor: model.phase == .scanning ? .accentColor : .green,
                    badge: model.totalBytes > 0 ? ByteFormat.string(model.totalBytes) : nil
                ) {
                    Text("Safe · Trash recoverable")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if !model.relevantRunningApps.isEmpty {
                runningAppsBanner
                    .padding(.horizontal, 22)
                    .padding(.top, 12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(model)
                    switch model.phase {
                    case .idle:
                        intro
                    case .cleaning:
                        CleaningProgressCard(
                            title: "Moving items to Trash…",
                            done: model.cleanupProgress.done,
                            total: model.cleanupProgress.total,
                            currentItemName: model.cleaningItemName,
                            totalBytes: model.cleaningTotalBytes
                        )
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
                .padding(22)
            }
            if model.phase == .ready || model.phase == .cleaning || (model.phase == .done && !model.groups.isEmpty) {
                bottomBar(model)
            }
        }
        .onAppear { model.refreshXcodeStatus() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            model.refreshXcodeStatus()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            model.refreshXcodeStatus()
        }
        .sheet(isPresented: $model.isConfirmationPresented) {
            ConfirmationSheet(model: model)
        }
    }

    private var runningAppsBanner: some View {
        let apps = model.relevantRunningApps
        let names = apps.map(\.displayName).joined(separator: ", ")
        let hints = Array(Set(apps.map(\.affectedHint))).sorted().joined(separator: "; ")
        let title = apps.count == 1 ? "\(names) is running." : "\(names) are running."
        return WarningBanner(
            title: title,
            detail: "Quit \(apps.count == 1 ? "it" : "them") before cleaning \(hints) to avoid active build errors."
        )
    }

    private func header(_ model: SmartScanViewModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title(model)).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(subtitle(model)).font(.system(size: 13)).foregroundStyle(.secondary)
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

    @ViewBuilder
    private func resultCard(_ model: SmartScanViewModel) -> some View {
        if let report = model.lastReport {
            CleanupSuccessCard(
                bytesRecovered: report.bytesRecovered,
                itemCount: report.trashedCount,
                verb: "moved to Trash",
                subtitle: "Restore anytime from the Trash with Put Back.",
                skippedCount: report.failedCount + report.rejectedCount,
                historyError: model.historyError,
                onContinue: { model.dismissResult() }
            )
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
            if !model.groups.isEmpty {
                HStack(spacing: 8) {
                    if model.hasReviewRequiredGroups {
                        Button("Select All Safe") { model.selectAllSafe() }
                            .controlSize(.small)
                    } else {
                        Button("Select All") { model.selectAll() }
                            .controlSize(.small)
                    }
                    if model.hasProjectArtifacts {
                        Button("Select 90d+ idle") { model.selectStale(olderThanDays: 90) }
                            .controlSize(.small)
                        Button("Select 30d+ idle") { model.selectStale(olderThanDays: 30) }
                            .controlSize(.small)
                    }
                    if !model.selection.isEmpty {
                        Button("Clear") { model.clearSelection() }
                            .controlSize(.small)
                    }
                    Spacer()
                    Text("Tip: Shift-click rows to select a range")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(model.groups) { group in
                let maxItemBytes = max(group.items.map(\.bytes).max() ?? 1, 1)
                let isExpanded = !collapsedGroups.contains(group.id)
                let isSafe = group.location.reclaimClass == .regenerable
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 10) {
                            if group.location.itemMode == .children {
                                Button {
                                    if isExpanded { collapsedGroups.insert(group.id) }
                                    else { collapsedGroups.remove(group.id) }
                                } label: {
                                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            Toggle(isOn: Binding(get: { model.isGroupFullySelected(group) },
                                                 set: { model.setGroup(group, selected: $0) })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Circle().fill(group.location.category.color).frame(width: 9, height: 9)
                                        Text(group.location.name).font(.system(size: 14, weight: .semibold))
                                        Text("\(group.items.count) \(group.items.count == 1 ? "item" : "items")")
                                            .font(.system(size: 12)).foregroundStyle(.secondary)
                                        Text(isSafe ? "Safe · Trash" : "Review")
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 7).padding(.vertical, 2)
                                            .background((isSafe ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                                            .foregroundStyle(isSafe ? .green : .orange)
                                    }
                                    if !group.location.summary.isEmpty {
                                        Text(group.location.summary)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            Spacer(minLength: 10)
                            HStack(spacing: 10) {
                                ProportionalRowBar(fraction: Double(group.bytes) / Double(maxGroupBytes),
                                                   color: group.location.category.color)
                                Text(ByteFormat.string(group.bytes))
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .frame(width: 78, alignment: .trailing)
                                if group.location.itemMode == .whole, let first = group.items.first {
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([first.url])
                                    } label: { Image(systemName: "magnifyingglass") }
                                        .buttonStyle(.borderless)
                                        .help("Reveal in Finder")
                                }
                            }
                        }
                        if group.location.itemMode == .children, isExpanded {
                            let visibleItems = Array(group.items.prefix(50))
                            Divider()
                            ForEach(visibleItems) { item in
                                itemRow(item, visibleItems: visibleItems, model: model,
                                        maxBytes: maxItemBytes, barColor: group.location.category.color)
                            }
                            if group.items.count > 50 {
                                Text("+ \(group.items.count - 50) smaller items (select the group to include them)")
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .disabled(model.phase == .cleaning)
    }

    private func itemRow(_ item: CleanupItem, visibleItems: [CleanupItem],
                         model: SmartScanViewModel, maxBytes: Int64, barColor: Color) -> some View {
        let selected = model.isSelected(item)
        return HStack(spacing: 10) {
            Image(systemName: selected ? "checkmark.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Text((item.url.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if item.isProjectArtifact, let date = item.modificationDate,
               let bucket = StalenessBucket.classify(lastActivity: date) {
                let days = max(0, Int(Date().timeIntervalSince(date) / 86_400))
                Text(bucket == .active ? "Active" : "\(days)d idle")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((bucket == .active ? Color.secondary : bucket.color).opacity(0.15), in: Capsule())
                    .foregroundStyle(bucket == .active ? Color.secondary : bucket.color)
            } else if let date = item.modificationDate {
                Text(date.formatted(.relative(presentation: .named)))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .trailing)
            }
            ProportionalRowBar(fraction: Double(item.bytes) / Double(maxBytes), color: barColor)
            Text(ByteFormat.string(item.bytes))
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Reveal in Finder")
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(selected ? Color.accentColor.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            let shift = NSEvent.modifierFlags.contains(.shift)
            model.toggle(item, shiftHeld: shift, in: visibleItems)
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
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(item.category.color).frame(width: 8, height: 8).padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("\(item.locationName) · \(item.title)")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                        if item.fileCount > 1 {
                                            Text("(\(item.fileCount) files)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Text(abbreviated(item.url))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                    if let usage = model.usageSummary(for: item), !usage.isEmpty {
                                        Text(usage)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(ByteFormat.string(item.bytes))
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                } label: { Image(systemName: "magnifyingglass").font(.caption) }
                                    .buttonStyle(.borderless)
                                    .help("Reveal in Finder")
                                Button {
                                    model.deselect(item)
                                } label: { Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.secondary) }
                                    .buttonStyle(.borderless)
                                    .help("Remove from cleanup list")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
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
