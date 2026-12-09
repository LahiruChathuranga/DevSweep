import SwiftUI
import AppKit
import DevSweepKit

struct OnboardingView: View {
    @Bindable var model: SettingsViewModel
    @State private var step = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule()
                            .fill(index == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: index == step ? 20 : 6, height: 6)
                            .animation(.smooth(duration: 0.2), value: step)
                    }
                }
                Spacer()
                Text("Step \(step + 1) of 3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Group {
                switch step {
                case 0: safetyStep
                case 1: permissionsStep
                default: readyStep
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260, alignment: .topLeading)

            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                } else {
                    Button {
                        model.completeOnboarding()
                    } label: {
                        Text("Skip")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if step < 2 {
                    Button("Continue") { step += 1 }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                } else {
                    Button("Start Using DevSweep") { model.completeOnboarding() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .padding(28)
        .frame(width: 520)
        .onAppear { model.refreshStatus() }
    }

    private var safetyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Welcome to DevSweep")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("A calm way to clear developer clutter. Here's what we promise before you scan anything.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 14) {
                promiseRow(symbol: "arrow.uturn.backward", color: .green,
                           title: "Trash first, always",
                           detail: "Caches and build files move to the Trash. Restore any of them with Put Back.")
                promiseRow(symbol: "checkmark.square", color: .accentColor,
                           title: "Nothing is preselected",
                           detail: "You choose every item. You review the full list before anything moves.")
                promiseRow(symbol: "exclamationmark.triangle", color: .orange,
                           title: "Permanent only where it must be",
                           detail: "Simulators are deleted with simctl and can't go to the Trash. We mark those in red and ask twice.")
                promiseRow(symbol: "lock", color: .secondary,
                           title: "Scans stay on your Mac",
                           detail: "DevSweep reads sizes and dates only. Nothing is uploaded.")
            }
            .padding(.top, 4)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Full Disk Access (optional)")
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("DevSweep works right away for most developer folders. Granting Full Disk Access in System Settings allows accurate scanning of protected locations.")
                .font(.callout)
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
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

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
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text("Start with Overview to see your interactive storage Sunburst, or jump straight into any cleaner.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                promiseRow(symbol: "sparkle.magnifyingglass", color: .accentColor,
                           title: "Overview & Smart Scan",
                           detail: "See where developer storage goes and clear regenerable caches safely.")
                promiseRow(symbol: "hammer", color: .cyan,
                           title: "Xcode Cleaner",
                           detail: "Clean DerivedData, Device Support, Archives, and old Simulators.")
                promiseRow(symbol: "terminal", color: .green,
                           title: "Developer Tools & Large Files",
                           detail: "Find stale node_modules, build folders, and oversized files across your Mac.")
            }
            .padding(.top, 4)
        }
    }

    private func promiseRow(symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color.opacity(0.15))
                    .frame(width: 30, height: 30)
                Image(systemName: symbol)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
