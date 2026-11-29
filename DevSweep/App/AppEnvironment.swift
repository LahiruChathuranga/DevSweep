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

    init(storageAnalytics: any StorageAnalyzing,
         scanEngine: any ScanEngine,
         cleanupEngine: any CleanupExecuting,
         historyStore: any CleanupHistoryStoring) {
        self.storageAnalytics = storageAnalytics
        self.overview = OverviewViewModel(analytics: storageAnalytics)
        self.smartScan = SmartScanViewModel(scanEngine: scanEngine, cleanupEngine: cleanupEngine,
                                            history: historyStore)
        self.history = HistoryViewModel(store: historyStore)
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
        return AppEnvironment(
            storageAnalytics: StorageAnalyticsService(),
            scanEngine: SmartScanService(),
            cleanupEngine: CleanupEngine(safetyGuard: SafetyGuard(homeDirectory: home)),
            historyStore: store)
    }
}
