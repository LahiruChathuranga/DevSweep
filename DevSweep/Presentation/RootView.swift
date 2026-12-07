import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var selection: AppRoute? = .overview

    var body: some View {
        NavigationSplitView {
            List(AppRoute.allCases, selection: $selection) { route in
                Label(route.title, systemImage: route.symbol)
                    .tag(route)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .top) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.accentColor)
                            .frame(width: 22, height: 22)
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("DevSweep")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 4)
            }
            .safeAreaInset(edge: .bottom) {
                sidebarDiskFooter
            }
        } detail: {
            switch selection ?? .overview {
            case .overview:
                OverviewView { route in selection = route }
            case .smartScan:
                SmartScanView(model: environment.smartScan)
            case .xcode:
                XcodeCleanerView()
            case .developerTools:
                DevToolsView(model: environment.devTools)
            case .largeFiles:
                LargeFilesView(model: environment.largeFiles)
            case .history:
                HistoryView()
            case .settings:
                SettingsView(model: environment.settings)
            case let route:
                ComingSoonView(route: route)
            }
        }
        .sheet(isPresented: Bindable(environment.settings).isOnboardingPresented) {
            OnboardingView(model: environment.settings)
        }
    }

    @ViewBuilder
    private var sidebarDiskFooter: some View {
        if let volume = environment.overview.volume {
            let usedFraction = Double(volume.usedBytes) / Double(max(volume.totalBytes, 1))
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                HStack {
                    Text(volume.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(ByteFormat.string(volume.availableBytes)) free")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.18))
                        Capsule()
                            .fill(Color.secondary.opacity(0.65))
                            .frame(width: max(4, proxy.size.width * min(1, max(0, usedFraction))))
                    }
                }
                .frame(height: 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }
}

/// Honest placeholder for screens that are not built yet.
struct ComingSoonView: View {
    let route: AppRoute

    var body: some View {
        ContentUnavailableView {
            Label(route.title, systemImage: route.symbol)
        } description: {
            Text("Not built yet. Planned for \(route.plannedPhase).")
        }
    }
}
