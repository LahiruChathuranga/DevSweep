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

    init(storageAnalytics: any StorageAnalyzing,
         scanEngine: any ScanEngine,
         cleanupEngine: any CleanupExecuting,
         historyStore: any CleanupHistoryStoring,
         xcodeScanEngine: any ScanEngine,
         xcodeCleanupEngine: any CleanupExecuting,
         simulatorService: any SimulatorServicing,
         xcodeMonitor: any XcodeProcessMonitoring) {
        self.storageAnalytics = storageAnalytics
        self.overview = OverviewViewModel(analytics: storageAnalytics)
        self.smartScan = SmartScanViewModel(scanEngine: scanEngine, cleanupEngine: cleanupEngine,
                                            history: historyStore)
        self.history = HistoryViewModel(store: historyStore)
        self.xcodeScan = SmartScanViewModel(scanEngine: xcodeScanEngine, cleanupEngine: xcodeCleanupEngine,
                                            history: historyStore, xcodeMonitor: xcodeMonitor)
        self.simulators = SimulatorsViewModel(service: simulatorService, history: historyStore)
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
            xcodeMonitor: NSWorkspaceXcodeMonitor())
    }
}
