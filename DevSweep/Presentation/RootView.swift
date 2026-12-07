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
                Text("DevSweep")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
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
