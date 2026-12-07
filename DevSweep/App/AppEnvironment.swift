import Foundation
import Observation
import DevSweepKit

/// Dependency container. Everything is protocol-typed so tests can inject fakes.
@MainActor
@Observable
final class AppEnvironment {
    let storageAnalytics: any StorageAnalyzing
    let overview: OverviewViewModel
    let smartScan: SmartScanViewModel
    let history: HistoryViewModel
    let xcodeScan: SmartScanViewModel
    let simulators: SimulatorsViewModel
    let devTools: DevToolsViewModel
    let largeFiles: LargeFilesViewModel
    let settings: SettingsViewModel

    init(storageAnalytics: any StorageAnalyzing,
         scanEngine: any ScanEngine,
         cleanupEngine: any CleanupExecuting,
         historyStore: any CleanupHistoryStoring,
         xcodeScanEngine: any ScanEngine,
         xcodeCleanupEngine: any CleanupExecuting,
         simulatorService: any SimulatorServicing,
         xcodeMonitor: any XcodeProcessMonitoring,
         devToolsScanEngine: any ScanEngine,
         devToolsCleanupEngine: any CleanupExecuting,
         scanRootsStore: any ScanRootsStoring,
         largeFilesScanEngine: any ScanEngine,
         largeFilesCleanupEngine: any CleanupExecuting,
         largeFileSettings: LargeFileSettings,
         permissionChecker: any PermissionChecking,
         preferencesStore: any AppPreferencesStoring) {
        self.storageAnalytics = storageAnalytics
        self.overview = OverviewViewModel(analytics: storageAnalytics)
        self.smartScan = SmartScanViewModel(scanEngine: scanEngine, cleanupEngine: cleanupEngine,
                                            history: historyStore)
        self.history = HistoryViewModel(store: historyStore)
        self.xcodeScan = SmartScanViewModel(scanEngine: xcodeScanEngine, cleanupEngine: xcodeCleanupEngine,
                                            history: historyStore, xcodeMonitor: xcodeMonitor)
        self.simulators = SimulatorsViewModel(service: simulatorService, history: historyStore)
        let devToolsScan = SmartScanViewModel(scanEngine: devToolsScanEngine, cleanupEngine: devToolsCleanupEngine,
                                              history: historyStore)
        self.devTools = DevToolsViewModel(scan: devToolsScan, rootsStore: scanRootsStore)
        self.settings = SettingsViewModel(permissions: permissionChecker,
                                          preferences: preferencesStore,
                                          rootsStore: scanRootsStore,
                                          largeFileSettings: largeFileSettings,
                                          history: historyStore)
        let largeFilesScan = SmartScanViewModel(scanEngine: largeFilesScanEngine,
                                                cleanupEngine: largeFilesCleanupEngine,
                                                history: historyStore)
        self.largeFiles = LargeFilesViewModel(scan: largeFilesScan, settings: largeFileSettings)
    }

    static func live() -> AppEnvironment {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let store: any CleanupHistoryStoring
        if let persistent = try? SwiftDataCleanupHistoryStore.make() {
            store = persistent
        } else {
            DevSweepLog.cleanup.error("History store unavailable; falling back to in-memory")
            store = (try? SwiftDataCleanupHistoryStore.make(inMemory: true))!
        }
        let xcodeLocations = DevLocationCatalog.all.filter { $0.category == .xcode }
        let allowed: Set<ReclaimClass> = [.regenerable, .reviewRequired]

        let rootsStore = UserDefaultsScanRootsStore(home: home)
        let devToolCategories: Set<StorageCategory> = [.node, .mobile, .python]
        let devToolLocations = DevLocationCatalog.all.filter {
            devToolCategories.contains($0.category) && $0.reclaimClass == .regenerable
        }
        let devToolsScanEngine = CompositeScanEngine([
            SmartScanService(homeDirectory: home, locations: devToolLocations),
            ProjectArtifactScanner(rootsProvider: { rootsStore.roots() })
        ])
        let devToolsCleanupEngine = CleanupEngine(safetyGuard: CompositeValidator([
            SafetyGuard(homeDirectory: home, locations: devToolLocations),
            ProjectArtifactGuard(home: home, rootsProvider: { rootsStore.roots() })
        ]))

        let preferencesStore = UserDefaultsAppPreferencesStore()
        let largeFileSettings = LargeFileSettings(minimumBytes: preferencesStore.defaultLargeFileMinimumBytes)
        let largeFilesScanEngine = LargeFileScanner(home: home, settings: largeFileSettings)
        let largeFilesCleanupEngine = CleanupEngine(safetyGuard: LargeFileGuard(rootsProvider: { [home] }))

        return AppEnvironment(
            storageAnalytics: StorageAnalyticsService(),
            scanEngine: SmartScanService(),
            cleanupEngine: CleanupEngine(safetyGuard: SafetyGuard(homeDirectory: home)),
            historyStore: store,
            xcodeScanEngine: SmartScanService(locations: xcodeLocations, includedClasses: allowed),
            xcodeCleanupEngine: CleanupEngine(safetyGuard: SafetyGuard(homeDirectory: home,
                                                                       locations: xcodeLocations,
                                                                       allowedClasses: allowed)),
            simulatorService: SimulatorService(),
            xcodeMonitor: NSWorkspaceXcodeMonitor(),
            devToolsScanEngine: devToolsScanEngine,
            devToolsCleanupEngine: devToolsCleanupEngine,
            scanRootsStore: rootsStore,
            largeFilesScanEngine: largeFilesScanEngine,
            largeFilesCleanupEngine: largeFilesCleanupEngine,
            largeFileSettings: largeFileSettings,
            permissionChecker: LocalPermissionChecker(home: home),
            preferencesStore: preferencesStore)
    }
}
