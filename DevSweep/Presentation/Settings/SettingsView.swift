import SwiftUI
import AppKit
import DevSweepKit

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Bindable var model: SettingsViewModel
    @State private var confirmClearHistory = false

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader("Settings", dotColor: .secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    permissionsCard
                    menuBarAndWidgetCard
                    projectFoldersCard
                    largeFilesCard
                    updatesCard
                    safetyAndDataCard
                }
                .padding(22)
            }
        }
        .onAppear { model.refreshStatus() }
        .alert("Clear cleanup history?", isPresented: $confirmClearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                Task {
                    await model.clearHistory()
                    await environment.history.load()
                }
            }
        } message: {
            Text("This only removes the log inside DevSweep. Nothing in your Trash or on disk is changed.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Settings")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Permissions, scan folders, and safety defaults.")
                .foregroundStyle(.secondary)
        }
    }

    private var permissionsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Full Disk Access", systemImage: "lock.shield")
                        .font(.headline)
                    Spacer()
                    statusBadge(model.fullDiskAccessStatus)
                }
                Text("DevSweep can scan most developer caches without Full Disk Access. Granting it lets macOS report accurate sizes for protected folders.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("Open System Settings…") {
                        NSWorkspace.shared.open(model.fullDiskAccessSettingsURL)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Refresh Status") {
                        model.refreshStatus()
                    }
                }
            }
        }
    }

    private func statusBadge(_ status: PermissionStatus) -> some View {
        let (label, color): (String, Color) = switch status {
        case .granted: ("Granted", .green)
        case .denied: ("Not Granted", .orange)
        case .unknown: ("Unknown", .secondary)
        }
        return Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var menuBarAndWidgetCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Menu Bar & Disk Alerts", systemImage: "menubar.rectangle")
                    .font(.headline)
                Toggle("Show live disk status in the macOS Menu Bar", isOn: $model.showMenuBarExtra)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Warn when free disk space drops below")
                        Text("Used by the Menu Bar monitor and Desktop Widgets to highlight low-disk warnings.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Low disk warning", selection: $model.lowDiskWarningGB) {
                        ForEach(SettingsViewModel.lowDiskWarningOptionsGB, id: \.self) { gb in
                            Text("\(gb) GB").tag(gb)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
            }
        }
    }

    private var projectFoldersCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Project Folders", systemImage: "folder")
                        .font(.headline)
                    Spacer()
                    Button("Add Folder…", systemImage: "plus") { pickFolder() }
                }
                Text("Folders scanned by Developer Tools for marker-verified build artifacts (node_modules, Pods, .build, .venv, etc.).")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if model.roots.isEmpty {
                    Text("No project folders configured.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(model.roots, id: \.path) { url in
                            HStack {
                                Text((url.path as NSString).abbreviatingWithTildeInPath)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    model.removeRoot(url)
                                    environment.devTools.refreshRoots()
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help("Remove folder")
                            }
                            if url != model.roots.last { Divider() }
                        }
                    }
                }

                if let error = model.rootError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var largeFilesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Large Files", systemImage: "doc.zipper")
                    .font(.headline)
                HStack {
                    Text("Default minimum size")
                    Spacer()
                    Picker("Default minimum size", selection: Binding(
                        get: { model.defaultLargeFileMinimumBytes },
                        set: { model.setDefaultLargeFileMinimumBytes($0) }
                    )) {
                        ForEach(LargeFilesViewModel.thresholdOptions, id: \.bytes) { option in
                            Text(option.label).tag(option.bytes)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
            }
        }
    }

    private var updatesCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Updates", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline)
                    Spacer()
                    Text("v\(UpdateCheckerService.currentAppVersion)")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .foregroundStyle(.secondary)
                }
                Text("Download, verify, and install new DevSweep releases directly in-app via Sparkle, or update with `brew upgrade --cask devsweep`.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle("Check for updates automatically", isOn: Bindable(environment.updater).automaticallyChecksForUpdates)
                    .font(.callout)
                Button("Check for Updates…") {
                    environment.updater.checkForUpdates()
                }
                .disabled(!environment.updater.canCheckForUpdates)
            }
        }
    }

    private var safetyAndDataCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Safety & App Data", systemImage: "checkmark.shield")
                    .font(.headline)
                Text("Caches, project artifacts, archives, and large files always move to the Trash so you can restore them with Put Back. Simulators are deleted through Apple's simctl tool only after explicit confirmation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button("Show Welcome Walkthrough…") {
                        model.showOnboarding()
                    }
                    Button("Clear Cleanup History…", role: .destructive) {
                        confirmClearHistory = true
                    }
                }
                if let message = model.historyClearedMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        if panel.runModal() == .OK, let url = panel.url {
            model.addRoot(url)
            environment.devTools.refreshRoots()
        }
    }
}
