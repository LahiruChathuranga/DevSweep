import SwiftUI
import DevSweepKit

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var systemScheme
    @State private var selection: AppRoute = .overview
    @State private var xcodeTab: XcodeCleanerView.Tab = .files
    @State private var isSidebarVisible = true
    @State private var sidebarFilter = ""
    @State private var appearance: StudioAppearance = .system

    private var effectiveScheme: ColorScheme {
        appearance.colorScheme ?? systemScheme
    }

    private var filteredRoutes: [AppRoute] {
        let query = sidebarFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return AppRoute.allCases }
        return AppRoute.allCases.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 10) {
            topStudioBar
            HStack(spacing: 10) {
                if isSidebarVisible {
                    sidebarPane
                        .frame(width: 224)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                StudioPane {
                    detailContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .background(StudioPalette.canvas(effectiveScheme).ignoresSafeArea())
        .background(StudioWindowConfigurator())
        .preferredColorScheme(appearance.colorScheme)
        .animation(.smooth(duration: 0.22), value: isSidebarVisible)
        .sheet(isPresented: Bindable(environment.settings).isOnboardingPresented) {
            OnboardingView(model: environment.settings)
                .preferredColorScheme(appearance.colorScheme)
        }
        .task {
            await environment.history.load()
        }
    }

    // MARK: - Floating Liquid-Glass Top Bar (SwiftDen style)

    private var topStudioBar: some View {
        HStack(spacing: 10) {
            // Reserve space for macOS traffic lights
            Spacer().frame(width: 66)

            Button {
                isSidebarVisible.toggle()
            } label: {
                GlassPill {
                    Image(systemName: "sidebar.left")
                        .font(.callout.weight(.medium))
                }
            }
            .buttonStyle(.plain)
            .help(isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")

            GlassPill {
                HStack(spacing: 8) {
                    Image(systemName: selection.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(selection.title)
                        .font(.callout.weight(.semibold))
                    if let subtitle = activeSubtitle {
                        Divider().frame(height: 12)
                        Text(subtitle)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            // Center-right primary Liquid Glass action pill (like SwiftDen's Run pill)
            primaryActionPill

            Spacer()

            // Right utility pills
            HStack(spacing: 6) {
                Button {
                    appearance = appearance.next()
                } label: {
                    GlassPill {
                        Image(systemName: appearance.symbol)
                            .font(.callout)
                    }
                }
                .buttonStyle(.plain)
                .help("Appearance: \(appearance.rawValue) (click to switch)")

                Button {
                    selection = .settings
                } label: {
                    GlassPill {
                        Image(systemName: "gearshape")
                            .font(.callout)
                            .foregroundStyle(selection == .settings ? Color.accentColor : .primary)
                    }
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    @ViewBuilder
    private var primaryActionPill: some View {
        switch selection {
        case .overview:
            HStack(spacing: 6) {
                Button {
                    environment.overview.isScanning ? environment.overview.cancel() : environment.overview.refresh()
                } label: {
                    GlassPill(tint: .accentColor) {
                        HStack(spacing: 6) {
                            Image(systemName: environment.overview.isScanning ? "stop.fill" : "play.fill")
                                .font(.caption)
                            Text(environment.overview.isScanning ? "Stop" : "Scan Mac")
                                .font(.callout.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)

                if environment.overview.summary.potentialCleanupBytes > 0 {
                    Button {
                        openSmartScan(autoStart: true)
                    } label: {
                        GlassPill {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                                Text("Review \(ByteFormat.string(environment.overview.summary.potentialCleanupBytes))")
                                    .font(.caption.weight(.medium).monospacedDigit())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

        case .smartScan:
            scanPill(model: environment.smartScan)
        case .developerTools:
            scanPill(model: environment.devTools.scan)
        case .largeFiles:
            scanPill(model: environment.largeFiles.scan)
        case .duplicates:
            scanPill(model: environment.duplicates.scan)
        case .xcode:
            if xcodeTab == .simulators {
                HStack(spacing: 6) {
                    Button {
                        Task { await environment.simulators.load() }
                    } label: {
                        GlassPill(tint: .accentColor) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise").font(.caption)
                                Text("Refresh").font(.callout.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(environment.simulators.phase == .loading || environment.simulators.phase == .deleting)

                    if environment.simulators.hasSelection {
                        Button {
                            environment.simulators.clearSelection()
                        } label: {
                            GlassPill {
                                Text("Clear (\(environment.simulators.totalSelectedCount))")
                                    .font(.caption.weight(.medium))
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(environment.simulators.phase == .deleting)
                    }
                }
            } else {
                scanPill(model: environment.xcodeScan)
            }
        case .history:
            Button {
                Task { await environment.history.load() }
            } label: {
                GlassPill {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise").font(.caption)
                        Text("Refresh").font(.caption.weight(.medium))
                    }
                }
            }
            .buttonStyle(.plain)
        default:
            EmptyView()
        }
    }

    private func scanPill(model: SmartScanViewModel) -> some View {
        HStack(spacing: 6) {
            Button {
                model.phase == .scanning ? model.cancelScan() : model.startScan()
            } label: {
                GlassPill(tint: .accentColor) {
                    HStack(spacing: 6) {
                        Image(systemName: model.phase == .scanning ? "stop.fill" : "play.fill")
                            .font(.caption)
                        Text(model.phase == .scanning ? "Stop" : "Scan")
                            .font(.callout.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .disabled(model.phase == .cleaning)

            if !model.selection.isEmpty {
                Button {
                    model.clearSelection()
                } label: {
                    GlassPill {
                        Text("Clear (\(model.selection.count))")
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.plain)
                .disabled(model.phase == .cleaning)
            }
        }
    }

    private var activeSubtitle: String? {
        switch selection {
        case .overview:
            if let date = environment.overview.lastScanDate {
                return date.formatted(.relative(presentation: .named))
            }
            return nil
        case .smartScan:
            return environment.smartScan.totalBytes > 0 ? ByteFormat.string(environment.smartScan.totalBytes) : "Safe caches"
        case .xcode:
            return "Build files & Simulators"
        case .developerTools:
            return "\(environment.devTools.roots.count) folders"
        case .largeFiles:
            return "≥ \(ByteFormat.string(environment.largeFiles.minimumBytes))"
        case .duplicates:
            return "≥ \(ByteFormat.string(environment.duplicates.minimumBytes))"
        case .history:
            return environment.history.totalBytes > 0 ? ByteFormat.string(environment.history.totalBytes) + " recovered" : nil
        default:
            return nil
        }
    }

    // MARK: - Floating Rounded Sidebar Pane

    private var sidebarPane: some View {
        StudioPane {
            VStack(spacing: 0) {
                HStack {
                    Text("DEVSWEEP")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        environment.settings.showOnboarding()
                    } label: {
                        Image(systemName: "questionmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Show Welcome Walkthrough")
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                // Compact filter box (like SwiftDen's "Filter notebooks...")
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter tools…", text: $sidebarFilter)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !sidebarFilter.isEmpty {
                        Button { sidebarFilter = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05), in: Capsule())
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(filteredRoutes) { route in
                            sidebarRow(route)
                        }
                    }
                    .padding(.horizontal, 10)
                }

                sidebarDiskFooter
            }
        }
    }

    private func sidebarRow(_ route: AppRoute) -> some View {
        let isSelected = selection == route
        return Button {
            selection = route
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                        .frame(width: 26, height: 26)
                    Image(systemName: route.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(route.title)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let meta = routeSubtitle(route) {
                        Text(meta)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.08) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? StudioPalette.border(effectiveScheme) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func routeSubtitle(_ route: AppRoute) -> String? {
        switch route {
        case .overview:
            let bytes = environment.overview.summary.developmentBytes
            return bytes > 0 ? "\(ByteFormat.string(bytes)) dev" : "Dashboard"
        case .smartScan:
            let bytes = environment.overview.summary.potentialCleanupBytes
            return bytes > 0 ? "\(ByteFormat.string(bytes)) safe" : "Safe caches"
        case .xcode: return "Caches & Simulators"
        case .developerTools: return "Project artifacts"
        case .largeFiles: return "Oversized files"
        case .duplicates: return "SHA-256 duplicates"
        case .history:
            let bytes = environment.history.totalBytes
            return bytes > 0 ? "\(ByteFormat.string(bytes)) freed" : "Cleanup log"
        case .settings: return "Permissions & folders"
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
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(ByteFormat.string(volume.availableBytes)) free")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(Color.accentColor.opacity(0.75))
                            .frame(width: max(4, proxy.size.width * min(1, max(0, usedFraction))))
                    }
                }
                .frame(height: 4)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .padding(.top, 6)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selection {
        case .overview:
            OverviewView(
                onNavigate: { route in
                    if route == .smartScan {
                        openSmartScan(autoStart: true)
                    } else {
                        selection = route
                    }
                },
                onSelectCategory: { category in
                    switch category {
                    case .xcode:
                        xcodeTab = .files
                        selection = .xcode
                    case .simulators:
                        xcodeTab = .simulators
                        selection = .xcode
                    case .node, .mobile, .python:
                        selection = .developerTools
                    case .largeFiles:
                        selection = .largeFiles
                    case .docker, .aiModels:
                        break
                    }
                }
            )
        case .smartScan:
            SmartScanView(model: environment.smartScan)
        case .xcode:
            XcodeCleanerView(tab: $xcodeTab)
        case .developerTools:
            DevToolsView(model: environment.devTools)
        case .largeFiles:
            LargeFilesView(model: environment.largeFiles)
        case .duplicates:
            DuplicatesView(model: environment.duplicates)
        case .history:
            HistoryView()
        case .settings:
            SettingsView(model: environment.settings)
        }
    }
    private func openSmartScan(autoStart: Bool) {
        selection = .smartScan
        if autoStart, environment.smartScan.phase == .idle {
            environment.smartScan.startScan()
        }
    }
}

/// Honest placeholder for screens that are not built yet.
struct ComingSoonView: View {
    let route: AppRoute

    var body: some View {
        VStack(spacing: 0) {
            StudioPaneHeader(route.title, dotColor: .secondary, badge: route.plannedPhase)
            ZStack {
                DotGridBackground()
                ContentUnavailableView {
                    Label(route.title, systemImage: route.symbol)
                } description: {
                    Text("Not built yet. Planned for \(route.plannedPhase).")
                }
            }
        }
    }
}
