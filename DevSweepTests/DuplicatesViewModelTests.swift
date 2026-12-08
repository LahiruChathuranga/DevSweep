import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

private struct StaticBatchesScan: ScanEngine {
    let batches: [ScanBatch]
    var scannableCount: Int { batches.count }
    func scan() -> AsyncStream<ScanBatch> {
        AsyncStream { c in
            for b in batches { c.yield(b) }
            c.finish()
        }
    }
}

private struct NoopDuplicateCleanup: CleanupExecuting {
    func execute(_ plan: CleanupPlan, progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
}

private actor NoopDuplicateHistory: CleanupHistoryStoring {
    func save(_ report: CleanupReport) async throws -> CleanupRecord? { nil }
    func records() async throws -> [CleanupRecord] { [] }
    func totalBytesRecovered() async throws -> Int64 { 0 }
    func clear() async throws {}
}

@MainActor
@Suite("DuplicatesViewModel")
struct DuplicatesViewModelTests {
    @Test func selectExtraCopiesKeepsOldestAndComputesReclaimableWaste() async throws {
        let loc = DevLocation(id: "duplicate.abc", name: "photo.jpg (3 copies)", category: .largeFiles,
                              relativePath: "", reclaimClass: .reviewRequired, summary: "", itemMode: .children)
        let i1 = CleanupItem(url: URL(fileURLWithPath: "/t/old.jpg"), locationID: loc.id, locationName: "Duplicate",
                             category: .largeFiles, bytes: 10_000, fileCount: 1, modificationDate: Date(timeIntervalSince1970: 100))
        let i2 = CleanupItem(url: URL(fileURLWithPath: "/t/mid.jpg"), locationID: loc.id, locationName: "Duplicate",
                             category: .largeFiles, bytes: 10_000, fileCount: 1, modificationDate: Date(timeIntervalSince1970: 200))
        let i3 = CleanupItem(url: URL(fileURLWithPath: "/t/new.jpg"), locationID: loc.id, locationName: "Duplicate",
                             category: .largeFiles, bytes: 10_000, fileCount: 1, modificationDate: Date(timeIntervalSince1970: 300))

        let scan = SmartScanViewModel(scanEngine: StaticBatchesScan(batches: [ScanBatch(location: loc, items: [i1, i2, i3])]),
                                      cleanupEngine: NoopDuplicateCleanup(),
                                      history: NoopDuplicateHistory())
        let settings = DuplicateSettings(minimumBytes: 1_000_000)
        let model = DuplicatesViewModel(scan: scan, settings: settings)

        scan.startScan()
        for _ in 0..<200 where scan.phase != .ready { try await Task.sleep(for: .milliseconds(10)) }

        #expect(model.reclaimableWasteBytes == 20_000)
        model.selectExtraCopiesKeepingOldest()
        #expect(!scan.isSelected(i1))
        #expect(scan.isSelected(i2))
        #expect(scan.isSelected(i3))
        #expect(scan.selectedBytes == 20_000)
        #expect(!model.hasFullySelectedGroup)

        scan.toggle(i1)
        #expect(model.hasFullySelectedGroup)
    }

    @Test func singleRemainingItemIsFilteredOutOfActiveGroups() async throws {
        let loc = DevLocation(id: "duplicate.single", name: "solo.jpg (2 copies)", category: .largeFiles,
                              relativePath: "", reclaimClass: .reviewRequired, summary: "", itemMode: .children)
        let solo = CleanupItem(url: URL(fileURLWithPath: "/t/solo.jpg"), locationID: loc.id, locationName: "Duplicate",
                               category: .largeFiles, bytes: 10_000, fileCount: 1, modificationDate: nil)
        let scan = SmartScanViewModel(scanEngine: StaticBatchesScan(batches: [ScanBatch(location: loc, items: [solo])]),
                                      cleanupEngine: NoopDuplicateCleanup(),
                                      history: NoopDuplicateHistory())
        let model = DuplicatesViewModel(scan: scan, settings: DuplicateSettings())
        scan.startScan()
        for _ in 0..<200 where scan.phase != .ready { try await Task.sleep(for: .milliseconds(10)) }

        #expect(model.activeGroups.isEmpty)
        #expect(model.reclaimableWasteBytes == 0)
    }
}
