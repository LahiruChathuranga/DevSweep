import SwiftUI
import AppKit
import DevSweepKit

struct LargeFilesView: View {
    @Bindable var model: LargeFilesViewModel

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    switch model.scan.phase {
                    case .idle:
                        intro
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
                .padding(28)
            }
            if model.scan.phase == .ready || model.scan.phase == .cleaning { bottomBar }
        }
        .navigationTitle("Large Files")
        .toolbar {
            ToolbarItem {
                Button {
                    model.scan.phase == .scanning ? model.scan.cancelScan() : model.scan.startScan()
                } label: {
                    Label(model.scan.phase == .scanning ? "Stop" : "Scan",
                          systemImage: model.scan.phase == .scanning ? "stop.fill" : "doc.text.magnifyingglass")
                }
                .disabled(model.scan.phase == .cleaning)
            }
        }
        .sheet(isPresented: Bindable(model.scan).isConfirmationPresented) {
            ConfirmationSheet(model: model.scan)
        }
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
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headerTitle).font(.system(size: 30, weight: .bold, design: .rounded))
            Text(headerSubtitle).foregroundStyle(.secondary)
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

    private var resultCard: some View {
        Card {
            if let report = model.scan.lastReport {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(ByteFormat.string(report.bytesRecovered)) moved to Trash")
                        .font(.title2.weight(.semibold))
                    Text("\(report.trashedCount) files")
                    if report.failedCount + report.rejectedCount > 0 {
                        Label("\(report.failedCount + report.rejectedCount) items were skipped or failed and were left untouched.",
                              systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if let message = model.scan.historyError {
                        Label(message, systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange)
                    }
                    Button("Continue") { model.scan.dismissResult() }.padding(.top, 4)
                }
            }
        }
    }

    @ViewBuilder
    private var kindBreakdownCard: some View {
        let totals = Dictionary(grouping: model.allItems) { LargeFileKind.kind(for: $0.url) }
            .mapValues { $0.reduce(Int64(0)) { $0 + $1.bytes } }
        let entries = totals
            .map { kind, bytes in
                RankedBarEntry(id: kind.rawValue, label: kind.displayName, bytes: bytes, color: color(for: kind))
            }
            .sorted { $0.bytes > $1.bytes }
        if entries.count > 1 {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Breakdown by file type").font(.headline)
                        Spacer()
                        if model.selectedKind != nil {
                            Button("Show all") { model.selectedKind = nil }
                                .controlSize(.small)
                        } else {
                            Text("Click a bar to filter")
                                .font(.caption).foregroundStyle(.secondary)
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
        let maxBytes = max(model.filteredItems.map(\.bytes).max() ?? 1, 1)
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                if model.filteredItems.isEmpty && model.scan.phase != .scanning {
                    Text("No matching files.")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 10) {
                        CardEyebrow("Name")
                        Spacer()
                        CardEyebrow("Kind").frame(width: 82, alignment: .center)
                        CardEyebrow("Modified").frame(width: 82, alignment: .trailing)
                        Spacer().frame(width: 64)
                        CardEyebrow("Size").frame(width: 72, alignment: .trailing)
                        Spacer().frame(width: 20)
                    }
                    .padding(.bottom, 2)
                    Divider()
                    ForEach(model.filteredItems) { item in
                        let kind = LargeFileKind.kind(for: item.url)
                        HStack(spacing: 10) {
                            Toggle(isOn: Binding(
                                get: { model.scan.isSelected(item) },
                                set: { _ in model.scan.toggle(item) }
                            )) {
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                        .resizable()
                                        .frame(width: 22, height: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.displayName).lineLimit(1).truncationMode(.middle)
                                        Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                            }
                            Spacer()
                            Text(item.locationName)
                                .font(.caption2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(color(for: kind).opacity(0.14), in: Capsule())
                                .foregroundStyle(color(for: kind))
                            if let date = item.modificationDate {
                                Text(date.formatted(.relative(presentation: .named)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ProportionalRowBar(fraction: Double(item.bytes) / Double(maxBytes),
                                               color: color(for: kind))
                            Text(ByteFormat.string(item.bytes))
                                .monospacedDigit()
                                .fontWeight(.medium)
                                .frame(width: 72, alignment: .trailing)
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                                .help("Reveal in Finder")
                        }
                        if item.id != model.filteredItems.last?.id { Divider() }
                    }
                }
            }
        }
        .disabled(model.scan.phase == .cleaning)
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
