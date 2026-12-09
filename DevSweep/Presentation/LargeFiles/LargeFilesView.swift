import SwiftUI
import AppKit
import DevSweepKit

struct LargeFilesView: View {
    @Bindable var model: LargeFilesViewModel

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Large Files",
                dotColor: model.scan.phase == .scanning ? .accentColor : .purple,
                badge: model.filteredItems.isEmpty ? nil : "\(model.filteredItems.count) files · \(ByteFormat.string(model.filteredBytes))"
            )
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
                            title: "Moving files to Trash…",
                            done: model.scan.cleanupProgress.done,
                            total: model.scan.cleanupProgress.total,
                            currentItemName: model.scan.cleaningItemName,
                            totalBytes: model.scan.cleaningTotalBytes,
                            tint: .purple
                        )
                    case .done:
                        resultCard
                        if !model.allItems.isEmpty {
                            kindBreakdownCard
                            fileList
                        }
                    default:
                        if model.scan.phase == .ready, !model.allItems.isEmpty {
                            kindBreakdownCard
                        }
                        fileList
                    }
                }
                .padding(22)
            }
            if model.scan.phase == .ready || model.scan.phase == .cleaning || (model.scan.phase == .done && !model.allItems.isEmpty) {
                bottomBar
            }
        }
        .sheet(isPresented: Bindable(model.scan).isConfirmationPresented) {
            ConfirmationSheet(model: model.scan)
        }
        .onAppear { model.syncThreshold() }
    }

    private var controlsBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Text("Minimum size:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Minimum size", selection: Binding(
                    get: { model.minimumBytes },
                    set: { model.setThreshold($0) }
                )) {
                    ForEach(LargeFilesViewModel.thresholdOptions, id: \.bytes) { option in
                        Text(option.label).tag(option.bytes)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
                .disabled(model.scan.phase == .scanning || model.scan.phase == .cleaning)
            }

            if !model.availableKinds.isEmpty {
                Divider().frame(height: 18)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        kindChip(title: "All", isSelected: model.selectedKind == nil) {
                            model.selectedKind = nil
                        }
                        ForEach(model.availableKinds) { kind in
                            kindChip(title: kind.displayName, isSelected: model.selectedKind == kind) {
                                model.selectedKind = kind
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .background(.background.secondary)
    }

    private func kindChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.caption.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                        in: Capsule())
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .contentShape(Capsule())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headerTitle).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(headerSubtitle).font(.system(size: 13)).foregroundStyle(.secondary)
            if model.scan.phase == .scanning { ProgressView().controlSize(.small).padding(.top, 4) }
        }
    }

    private var headerTitle: String {
        switch model.scan.phase {
        case .idle: "Find your largest files."
        case .scanning: "Scanning home folder…"
        case .ready:
            model.filteredItems.isEmpty
                ? "No files above \(ByteFormat.string(model.minimumBytes))."
                : "\(ByteFormat.string(model.filteredBytes)) across \(model.filteredItems.count) files."
        case .cleaning: "Moving to Trash…"
        case .done: "Done."
        }
    }

    private var headerSubtitle: String {
        switch model.scan.phase {
        case .idle: "Scans your home folder while skipping Library, hidden folders, app bundles and node_modules."
        case .scanning: "Looking for files of \(ByteFormat.string(model.minimumBytes)) or larger."
        case .ready: "Nothing is preselected. Reveal files in Finder to inspect them before moving to Trash."
        case .cleaning: "\(model.scan.cleanupProgress.done) of \(model.scan.cleanupProgress.total)"
        case .done: "Removed files are in the Trash until you empty it."
        }
    }

    private var intro: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Finds large videos, disk images, archives, AI models and downloads.",
                      systemImage: "doc.badge.ellipsis")
                Label("System folders, ~/Library, app packages and hidden files are never touched.",
                      systemImage: "checkmark.shield")
                Label("Every file moves to the Trash so you can restore it with Put Back.",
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
                subtitle: "Restore anytime from the Trash with Put Back.",
                skippedCount: report.failedCount + report.rejectedCount,
                historyError: model.scan.historyError,
                onContinue: { model.scan.dismissResult() }
            )
        }
    }

    @ViewBuilder
    private var kindBreakdownCard: some View {
        let grouped = Dictionary(grouping: model.allItems) { LargeFileKind.kind(for: $0.url) }
        let entries = grouped
            .map { kind, items in
                let bytes = items.reduce(Int64(0)) { $0 + $1.bytes }
                let countLabel = "\(items.count) \(items.count == 1 ? "file" : "files")"
                return RankedBarEntry(id: kind.rawValue, label: kind.displayName, bytes: bytes,
                                      color: color(for: kind), detail: countLabel)
            }
            .sorted { $0.bytes > $1.bytes }
        if entries.count > 1 {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Breakdown by file type").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        if model.selectedKind != nil {
                            Button("Show all") { model.selectedKind = nil }
                                .controlSize(.small)
                        } else {
                            Text("Click a bar to filter")
                                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                    RankedBarChart(entries: entries, selectedID: model.selectedKind?.rawValue) { tappedID in
                        if let kind = LargeFileKind(rawValue: tappedID) {
                            model.selectedKind = (model.selectedKind == kind) ? nil : kind
                        }
                    }
                }
            }
        }
    }

    private func usageHint(for kind: LargeFileKind) -> String {
        switch kind {
        case .diskImage: "Disk image / installer — usually safe to remove once installed"
        case .archive: "Compressed archive — safe if already extracted or backed up"
        case .aiModel: "Local AI model weights — can be re-downloaded if needed"
        case .video: "Video recording or export — check before removing"
        case .audio: "Audio file — check before removing"
        case .image: "Image or design asset — check before removing"
        case .document: "Document or PDF — check before removing"
        case .developer: "Build artifact, database, or package"
        case .other: "Review in Finder before removing"
        }
    }

    private func color(for kind: LargeFileKind) -> Color {
        switch kind {
        case .video: .purple
        case .audio: .pink
        case .image: .mint
        case .archive: .orange
        case .diskImage: .indigo
        case .document: .blue
        case .developer: .cyan
        case .aiModel: .red
        case .other: .gray
        }
    }

    private var fileList: some View {
        let visible = model.filteredItems
        let maxBytes = max(visible.map(\.bytes).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 10) {
            if !visible.isEmpty {
                HStack(spacing: 8) {
                    Button("Select All Visible (\(visible.count))") {
                        model.scan.selectItems(visible)
                    }
                    .controlSize(.small)
                    if !model.scan.selection.isEmpty {
                        Button("Clear") { model.scan.clearSelection() }
                            .controlSize(.small)
                    }
                    Spacer()
                    Text("Tip: Shift-click rows to select a range")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    if visible.isEmpty && model.scan.phase != .scanning {
                        Text("No matching files.")
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 10) {
                            CardEyebrow("Name & Usage")
                            Spacer()
                            CardEyebrow("Kind").frame(width: 92, alignment: .center)
                            CardEyebrow("Modified").frame(width: 96, alignment: .trailing)
                            Spacer().frame(width: 88)
                            CardEyebrow("Size").frame(width: 78, alignment: .trailing)
                            Spacer().frame(width: 22)
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 2)
                        Divider()
                        ForEach(visible) { item in
                            let kind = LargeFileKind.kind(for: item.url)
                            let selected = model.scan.isSelected(item)
                            HStack(spacing: 10) {
                                Image(systemName: selected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 14))
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1).truncationMode(.middle)
                                    Text("\((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath) · \(usageHint(for: kind))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 8)
                                Text(item.locationName)
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(color(for: kind).opacity(0.14), in: Capsule())
                                    .foregroundStyle(color(for: kind))
                                    .frame(width: 92, alignment: .center)
                                Text(item.modificationDate?.formatted(.relative(presentation: .named)) ?? "—")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 96, alignment: .trailing)
                                ProportionalRowBar(fraction: Double(item.bytes) / Double(maxBytes),
                                                   color: color(for: kind))
                                Text(ByteFormat.string(item.bytes))
                                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                    .frame(width: 78, alignment: .trailing)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                } label: { Image(systemName: "magnifyingglass") }
                                    .buttonStyle(.borderless)
                                    .frame(width: 22)
                                    .help("Reveal in Finder")
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                            .background(selected ? Color.accentColor.opacity(0.08) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                let shift = NSEvent.modifierFlags.contains(.shift)
                                model.scan.toggle(item, shiftHeld: shift, in: visible)
                            }
                            if item.id != visible.last?.id { Divider() }
                        }
                    }
                }
            }
            .disabled(model.scan.phase == .cleaning)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            SelectionImpactBar(selectedBytes: model.scan.selectedBytes, totalBytes: model.scan.totalBytes, tint: .purple)
            Text(model.scan.selection.isEmpty
                 ? "Nothing selected"
                 : "\(model.scan.selectedItems.count) files · \(ByteFormat.string(model.scan.selectedBytes))")
                .foregroundStyle(.secondary)
            Spacer()
            if model.scan.phase == .cleaning {
                ProgressView().controlSize(.small)
            } else {
                Button("Review & Clean…") { model.scan.requestCleanup() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.scan.selection.isEmpty)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(.bar)
    }
}
