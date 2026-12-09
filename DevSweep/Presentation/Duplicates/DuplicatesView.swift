import SwiftUI
import AppKit
import DevSweepKit

struct DuplicatesView: View {
    @Bindable var model: DuplicatesViewModel

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Duplicates",
                dotColor: model.scan.phase == .scanning ? .accentColor : .orange,
                badge: model.activeGroups.isEmpty ? nil : "\(model.activeGroups.count) groups · \(ByteFormat.string(model.reclaimableWasteBytes)) extra"
            ) {
                Text("SHA-256 verified · Trash recoverable")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            controlsBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    switch model.scan.phase {
                    case .idle:
                        intro
                    case .cleaning:
                        CleaningProgressCard(
                            title: "Moving duplicate copies to Trash…",
                            done: model.scan.cleanupProgress.done,
                            total: model.scan.cleanupProgress.total,
                            currentItemName: model.scan.cleaningItemName,
                            totalBytes: model.scan.cleaningTotalBytes,
                            tint: .orange
                        )
                    case .done:
                        resultCard
                        if !model.activeGroups.isEmpty { groupList }
                    default:
                        if model.hasFullySelectedGroup {
                            WarningBanner(
                                title: "All copies selected.",
                                detail: "Every copy in at least one duplicate group is checked. Uncheck one copy per group if you want to keep the file."
                            )
                        }
                        groupList
                    }
                }
                .padding(22)
            }
            if model.scan.phase == .ready || model.scan.phase == .cleaning || (model.scan.phase == .done && !model.activeGroups.isEmpty) {
                bottomBar
            }
        }
        .sheet(isPresented: Bindable(model.scan).isConfirmationPresented) {
            ConfirmationSheet(model: model.scan)
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("Minimum size:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Minimum size", selection: Binding(
                    get: { model.minimumBytes },
                    set: { model.setThreshold($0) }
                )) {
                    ForEach(DuplicatesViewModel.thresholdOptions, id: \.bytes) { option in
                        Text(option.label).tag(option.bytes)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
                .disabled(model.scan.phase == .scanning || model.scan.phase == .cleaning)
            }

            Spacer()

            if !model.activeGroups.isEmpty {
                Button("Select Extra Copies (Keep Oldest)") {
                    model.selectExtraCopiesKeepingOldest()
                }
                .controlSize(.small)
                .disabled(model.scan.phase == .scanning || model.scan.phase == .cleaning)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(.background.secondary)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headerTitle).font(.system(size: 28, weight: .bold, design: .rounded))
            Text(headerSubtitle).foregroundStyle(.secondary)
            if model.scan.phase == .scanning { ProgressView().controlSize(.small).padding(.top, 4) }
        }
    }

    private var headerTitle: String {
        switch model.scan.phase {
        case .idle: "Find byte-identical duplicates."
        case .scanning: "Hashing files…"
        case .ready:
            model.activeGroups.isEmpty
                ? "No duplicates found."
                : "\(ByteFormat.string(model.reclaimableWasteBytes)) in extra copies."
        case .cleaning: "Moving to Trash…"
        case .done: "Done."
        }
    }

    private var headerSubtitle: String {
        switch model.scan.phase {
        case .idle: "Matches by exact size, edge hash, and full SHA-256. Skips ~/Library, hidden folders, .git, and node_modules."
        case .scanning: "Comparing files of \(ByteFormat.string(model.minimumBytes)) or larger."
        case .ready: "Nothing is preselected. Use 'Select Extra Copies' to keep the oldest copy in each group."
        case .cleaning: "\(model.scan.cleanupProgress.done) of \(model.scan.cleanupProgress.total)"
        case .done: "Removed copies are in the Trash until you empty it."
        }
    }

    private var intro: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Verified by full streaming SHA-256 — never guesses by filename alone.",
                      systemImage: "checkmark.seal")
                Label("System folders, ~/Library, app bundles, .git, and node_modules are always skipped.",
                      systemImage: "checkmark.shield")
                Label("Every removed copy goes to the Trash so you can restore it with Put Back.",
                      systemImage: "arrow.uturn.backward")
                Button("Start Scan") { model.scan.startScan() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 6)
            }
        }
    }

    @ViewBuilder
    private var resultCard: some View {
        if let report = model.scan.lastReport {
            CleanupSuccessCard(
                bytesRecovered: report.bytesRecovered,
                itemCount: report.trashedCount,
                verb: "moved to Trash",
                subtitle: "Duplicate copies can be restored with Put Back.",
                skippedCount: report.failedCount + report.rejectedCount,
                historyError: model.scan.historyError,
                onContinue: { model.scan.dismissResult() }
            )
        }
    }

    private var groupList: some View {
        VStack(spacing: 12) {
            ForEach(model.activeGroups) { group in
                let perFile = group.items.first?.bytes ?? 0
                let waste = perFile * Int64(max(0, group.items.count - 1))
                Card(padding: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(group.location.name).font(.headline)
                            Spacer()
                            Text("\(ByteFormat.string(waste)) reclaimable")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                        Divider()
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                            let selected = model.scan.isSelected(item)
                            HStack(spacing: 10) {
                                Image(systemName: selected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 14))
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.displayName)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1).truncationMode(.middle)
                                        if index == 0 {
                                            Text("Oldest")
                                                .font(.system(size: 11, weight: .semibold))
                                                .padding(.horizontal, 6).padding(.vertical, 1)
                                                .background(Color.green.opacity(0.15), in: Capsule())
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer(minLength: 8)
                                if let date = item.modificationDate {
                                    Text(date.formatted(.relative(presentation: .named)))
                                        .font(.system(size: 12)).foregroundStyle(.secondary)
                                }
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
                                model.scan.toggle(item, shiftHeld: shift, in: group.items)
                            }
                        }
                    }
                }
            }
        }
        .disabled(model.scan.phase == .cleaning)
    }

    private var bottomBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.scan.selection.isEmpty
                     ? "0 copies selected of \(ByteFormat.string(model.reclaimableWasteBytes)) reclaimable"
                     : "\(model.scan.selectedItems.count) copies · \(ByteFormat.string(model.scan.selectedBytes)) selected")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(model.scan.selection.isEmpty ? .secondary : .primary)
                SelectionImpactBar(selectedBytes: model.scan.selectedBytes,
                                   totalBytes: max(model.reclaimableWasteBytes, 1), tint: .orange)
            }
            Spacer()
            if model.scan.phase == .cleaning {
                ProgressView().controlSize(.small)
            } else {
                Button("Review & Clean…") { model.scan.requestCleanup() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.scan.selection.isEmpty)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
