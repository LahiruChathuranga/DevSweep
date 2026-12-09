import Foundation
import Observation
import WidgetKit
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
    let duplicates: DuplicatesViewModel
    let settings: SettingsViewModel
    let updater = SparkleUpdaterController()
    var selectedRoute: AppRoute = .overview
    var selectedXcodeTab: XcodeCleanerView.Tab = .files
    private let widgetStore: WidgetSnapshotStore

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
         duplicatesScanEngine: any ScanEngine,
         duplicatesCleanupEngine: any CleanupExecuting,
         duplicateSettings: DuplicateSettings,
         permissionChecker: any PermissionChecking,
         preferencesStore: any AppPreferencesStoring) {
        let historyVM = HistoryViewModel(store: historyStore)
        let overviewVM = OverviewViewModel(analytics: storageAnalytics)
        let reloadAfterCleanup: @MainActor () async -> Void = {
            await historyVM.load()
            overviewVM.refresh()
        }

        self.storageAnalytics = storageAnalytics
        self.widgetStore = WidgetSnapshotStore()
        self.overview = overviewVM
        self.history = historyVM
        let runningMonitor = NSWorkspaceRunningAppsMonitor()
        self.smartScan = SmartScanViewModel(scanEngine: scanEngine, cleanupEngine: cleanupEngine,
                                            history: historyStore, runningAppsMonitor: runningMonitor,
                                            onHistoryUpdated: reloadAfterCleanup)
        self.xcodeScan = SmartScanViewModel(scanEngine: xcodeScanEngine, cleanupEngine: xcodeCleanupEngine,
                                            history: historyStore, xcodeMonitor: xcodeMonitor,
                                            runningAppsMonitor: runningMonitor,
                                            onHistoryUpdated: reloadAfterCleanup)
        self.simulators = SimulatorsViewModel(service: simulatorService, history: historyStore,
                                              onHistoryUpdated: reloadAfterCleanup)
        let devToolsScan = SmartScanViewModel(scanEngine: devToolsScanEngine, cleanupEngine: devToolsCleanupEngine,
                                              history: historyStore, runningAppsMonitor: runningMonitor,
                                              onHistoryUpdated: reloadAfterCleanup)
        self.devTools = DevToolsViewModel(scan: devToolsScan, rootsStore: scanRootsStore)
        self.settings = SettingsViewModel(permissions: permissionChecker,
                                          preferences: preferencesStore,
                                          rootsStore: scanRootsStore,
                                          largeFileSettings: largeFileSettings,
                                          history: historyStore)
        let largeFilesScan = SmartScanViewModel(scanEngine: largeFilesScanEngine,
                                                cleanupEngine: largeFilesCleanupEngine,
                                                history: historyStore, onHistoryUpdated: reloadAfterCleanup)
        self.largeFiles = LargeFilesViewModel(scan: largeFilesScan, settings: largeFileSettings)
        let duplicatesScan = SmartScanViewModel(scanEngine: duplicatesScanEngine,
                                                cleanupEngine: duplicatesCleanupEngine,
                                                history: historyStore, onHistoryUpdated: reloadAfterCleanup)
        self.duplicates = DuplicatesViewModel(scan: duplicatesScan, settings: duplicateSettings)

        self.overview.onScanCompleted = { [weak self] in
            self?.publishWidgetSnapshot()
        }
        self.settings.onDiskThresholdChanged = { [weak self] in
            self?.publishWidgetSnapshot()
        }
    }

    func currentWidgetSnapshot() -> WidgetSnapshot {
        let warningBytes = Int64(settings.lowDiskWarningGB) * 1_000_000_000
        let volume = overview.volume ?? (try? storageAnalytics.volumeInfo())
        let summary = overview.summary
        let hasLiveScan = overview.lastScanDate != nil || !summary.categoryTotals.isEmpty
        let cached = hasLiveScan ? nil : widgetStore.load()

        let slices = hasLiveScan
            ? summary.categoryTotals.prefix(5).map {
                WidgetCategorySlice(id: $0.category.rawValue, name: $0.category.displayName, bytes: $0.bytes)
            }
            : (cached?.topCategories ?? [])

        return WidgetSnapshot(
            volumeName: volume?.name ?? cached?.volumeName ?? "Macintosh HD",
            totalBytes: volume?.totalBytes ?? cached?.totalBytes ?? 0,
            availableBytes: volume?.availableBytes ?? cached?.availableBytes ?? 0,
            developmentBytes: hasLiveScan ? summary.developmentBytes : (cached?.developmentBytes ?? 0),
            potentialCleanupBytes: hasLiveScan ? summary.potentialCleanupBytes : (cached?.potentialCleanupBytes ?? 0),
            reviewRequiredBytes: hasLiveScan ? summary.reviewRequiredBytes : (cached?.reviewRequiredBytes ?? 0),
            topCategories: slices,
            totalRecoveredBytes: history.totalBytes,
            lastScanDate: overview.lastScanDate ?? cached?.lastScanDate,
            warningThresholdBytes: warningBytes
        )
    }

    func publishWidgetSnapshot() {
        let snapshot = currentWidgetSnapshot()
        do {
            try widgetStore.save(snapshot)
            DevSweepLog.scan.info("Published widget snapshot: free=\(snapshot.availableBytes) safe=\(snapshot.potentialCleanupBytes) categories=\(snapshot.topCategories.count)")
        } catch {
            DevSweepLog.scan.error("Failed to save widget snapshot: \(error.localizedDescription, privacy: .public)")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "com.devsweep.widget.disk")
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Handles `devsweep://` deep links from Desktop Widgets and notifications.
    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "devsweep" else { return }
        switch (url.host ?? "").lowercased() {
        case "overview":
            selectedRoute = .overview
        case "smart-scan", "smartscan":
            selectedRoute = .smartScan
            if smartScan.phase == .idle { smartScan.startScan() }
        case "xcode":
            selectedXcodeTab = .files
            selectedRoute = .xcode
        case "simulators":
            selectedXcodeTab = .simulators
            selectedRoute = .xcode
        case "developer-tools", "devtools":
            selectedRoute = .developerTools
        case "large-files", "largefiles":
            selectedRoute = .largeFiles
        case "duplicates":
            selectedRoute = .duplicates
        case "history":
            selectedRoute = .history
        case "settings":
            selectedRoute = .settings
        default:
            selectedRoute = .overview
        }
    }

    static func live() -> AppEnvironment {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let store: any CleanupHistoryStoring
        if let persistent = try? SwiftDataCleanupHistoryStore.make() {
            store = persistent
        } else if let inMemory = try? SwiftDataCleanupHistoryStore.make(inMemory: true) {
            DevSweepLog.cleanup.error("Persistent history store unavailable; falling back to in-memory SwiftData")
            store = inMemory
        } else {
            DevSweepLog.cleanup.error("SwiftData unavailable; falling back to plain in-memory history")
            store = FallbackInMemoryHistoryStore()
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

        let duplicateSettings = DuplicateSettings()
        let duplicatesScanEngine = DuplicateScanner(home: home, settings: duplicateSettings)
        let duplicatesCleanupEngine = CleanupEngine(safetyGuard: DuplicateFileGuard(rootsProvider: { [home] }))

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
            duplicatesScanEngine: duplicatesScanEngine,
            duplicatesCleanupEngine: duplicatesCleanupEngine,
            duplicateSettings: duplicateSettings,
            permissionChecker: LocalPermissionChecker(home: home),
            preferencesStore: preferencesStore)
    }
}

/// Zero-dependency fallback if SwiftData cannot initialize.
private actor FallbackInMemoryHistoryStore: CleanupHistoryStoring {
    private var items: [CleanupRecord] = []

    func save(_ report: CleanupReport) async throws -> CleanupRecord? {
        guard !report.removedItems.isEmpty || report.failedCount > 0 else { return nil }
        let categories = Array(Set(report.removedItems.map { $0.category.displayName })).sorted()
        let record = CleanupRecord(date: report.date,
                                   categoryNames: categories,
                                   itemCount: report.removedCount,
                                   bytesRecovered: report.bytesRecovered,
                                   failedCount: report.failedCount,
                                   paths: report.removedItems.map { $0.url.path })
        items.insert(record, at: 0)
        return record
    }

    func records() async throws -> [CleanupRecord] { items }
    func totalBytesRecovered() async throws -> Int64 { items.reduce(0) { $0 + $1.bytesRecovered } }
    func clear() async throws { items = [] }
}
