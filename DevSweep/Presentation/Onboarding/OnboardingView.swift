import SwiftUI
import AppKit
import DevSweepKit

struct OnboardingView: View {
    @Bindable var model: SettingsViewModel
    @State private var step = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Welcome to DevSweep")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Spacer()
                Text("Step \(step + 1) of 3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Group {
                switch step {
                case 0: safetyStep
                case 1: permissionsStep
                default: readyStep
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)

            Divider()

            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                } else {
                    Button("Skip") { model.completeOnboarding() }
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if step < 2 {
                    Button("Continue") { step += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Start Using DevSweep") { model.completeOnboarding() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(28)
        .frame(width: 540)
        .onAppear { model.refreshStatus() }
    }

    private var safetyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Built for developers. Safe by default.")
                .font(.title3.weight(.semibold))
            Label("Scans are strictly read-only. Nothing is removed until you review every path and confirm.",
                  systemImage: "eye")
            Label("Caches, project build folders, archives and large files move to the Trash so you can Put Back.",
                  systemImage: "arrow.uturn.backward")
            Label("Your source code, .git folders, and ~/Library system files are protected by allow-list guards.",
                  systemImage: "checkmark.shield")
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Full Disk Access (optional)")
                .font(.title3.weight(.semibold))
            Text("DevSweep works right away for most developer folders. Granting Full Disk Access in System Settings allows accurate scanning of protected locations.")
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                statusLabel
                Spacer()
                Button("Refresh") { model.refreshStatus() }
                Button("Open System Settings…") {
                    NSWorkspace.shared.open(model.fullDiskAccessSettingsURL)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))

            Text("You can skip this now and enable it later in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch model.fullDiskAccessStatus {
        case .granted:
            Label("Full Disk Access is granted", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .denied:
            Label("Full Disk Access not granted", systemImage: "exclamationmark.circle")
                .foregroundStyle(.orange)
        case .unknown:
            Label("Permission status unknown", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You're ready to reclaim space.")
                .font(.title3.weight(.semibold))
            Label("Overview & Smart Scan — see where dev storage goes and clear regenerable caches.",
                  systemImage: "sparkle.magnifyingglass")
            Label("Xcode Cleaner — clean DerivedData, Device Support, Archives, and old Simulators.",
                  systemImage: "hammer")
            Label("Developer Tools & Large Files — find project build folders and oversized files across your Mac.",
                  systemImage: "terminal")
        }
    }
}
