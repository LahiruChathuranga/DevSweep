import SwiftUI
import AppKit
import DevSweepKit

struct DevToolsView: View {
    @Bindable var model: DevToolsViewModel

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader(
                "Developer Tools",
                dotColor: model.scan.phase == .scanning ? .accentColor : .green,
                badge: model.scan.totalBytes > 0 ? ByteFormat.string(model.scan.totalBytes) : "\(model.roots.count) folders"
            ) {
                Text("Global caches & project artifacts")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            rootsBar
            Divider()
            SmartScanView(
                model: model.scan,
                title: "Developer Tools",
                showPaneHeader: false,
                introLines: [
                    ("wrench.and.screwdriver", "Scans global toolchain caches (npm, Yarn, CocoaPods, Gradle, Pub, pip) and project build folders."),
                    ("folder.badge.gearshape", "Only removes build/dependency folders whose project marker file is present (e.g. package.json, Podfile, Package.swift)."),
                    ("arrow.uturn.backward", "Everything moves to the Trash so you can restore it with Put Back.")
                ])
        }
        .onAppear { model.refreshRoots() }
    }

    private var rootsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Project Folders", systemImage: "folder")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Add Folder…", systemImage: "plus") { pickFolder() }
                    .controlSize(.small)
                    .disabled(model.scan.phase == .scanning || model.scan.phase == .cleaning)
            }

            if model.roots.isEmpty {
                Text("No project folders configured. Global caches will still be scanned.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.roots, id: \.path) { url in
                            HStack(spacing: 4) {
                                Text((url.path as NSString).abbreviatingWithTildeInPath)
                                    .font(.caption)
                                Button {
                                    model.removeRoot(url)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18, height: 18)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Remove folder from scan")
                                .disabled(model.scan.phase == .scanning || model.scan.phase == .cleaning)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                    }
                }
            }

            if let error = model.rootError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .background(.background.secondary)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        if panel.runModal() == .OK, let url = panel.url {
            model.addRoot(url)
        }
    }
}
