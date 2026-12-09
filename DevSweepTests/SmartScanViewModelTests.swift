import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

// MARK: - Fakes

private struct FakeScanEngine: ScanEngine {
    var batches: [ScanBatch]
    var scannableCount: Int { batches.count }
    func scan() -> AsyncStream<ScanBatch> {
        AsyncStream { c in batches.forEach { c.yield($0) }; c.finish() }
    }
}

private struct NeverFinishingScanEngine: ScanEngine {
    var scannableCount: Int { 1 }
    func scan() -> AsyncStream<ScanBatch> { AsyncStream { _ in } }
}

private final class FakeCleanup: CleanupExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var _plans: [CleanupPlan] = []
    var failIDs: Set<String> = []
    var plans: [CleanupPlan] { lock.withLock { _plans } }

    func execute(_ plan: CleanupPlan, progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport {
        lock.withLock { _plans.append(plan) }
        let results = plan.items.enumerated().map { index, item -> CleanupItemResult in
            progress?(index + 1, plan.items.count)
            return CleanupItemResult(item: item, outcome: failIDs.contains(item.id) ? .failed("no") : .trashed)
        }
        return CleanupReport(date: Date(), results: results)
    }
}

private actor FakeHistory: CleanupHistoryStoring {
    var saved: [CleanupReport] = []
    var stored: [CleanupRecord] = []
    var shouldFail = false

    func setShouldFail(_ value: Bool) { shouldFail = value }
    func setStored(_ records: [CleanupRecord]) { stored = records }

    func save(_ report: CleanupReport) async throws -> CleanupRecord? {
        if shouldFail { throw NSError(domain: "x", code: 1) }
        saved.append(report)
        return nil
    }
    func records() async throws -> [CleanupRecord] {
        if shouldFail { throw NSError(domain: "x", code: 1) }
        return stored
    }
    func totalBytesRecovered() async throws -> Int64 { stored.reduce(0) { $0 + $1.bytesRecovered } }
    func clear() async throws { if shouldFail { throw NSError(domain: "x", code: 1) }; stored = [] }
}

// MARK: - Helpers

private let derivedData = DevLocation(id: "xcode.derivedData", name: "DerivedData", category: .xcode,
                                      relativePath: "x", reclaimClass: .regenerable, summary: "",
                                      itemMode: .children)
private let npm = DevLocation(id: "node.npm", name: "npm Cache", category: .node, relativePath: "n",
                              reclaimClass: .regenerable, summary: "")

private func item(_ path: String, _ bytes: Int64, location: DevLocation = derivedData) -> CleanupItem {
    CleanupItem(url: URL(fileURLWithPath: path), locationID: location.id, locationName: location.name,
                category: location.category, bytes: bytes, fileCount: 1, modificationDate: nil)
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
}

@MainActor
private func makeModel(batches: [ScanBatch], cleanup: FakeCleanup = FakeCleanup(),
                       history: FakeHistory = FakeHistory()) -> SmartScanViewModel {
    SmartScanViewModel(scanEngine: FakeScanEngine(batches: batches), cleanupEngine: cleanup, history: history)
}

private let sampleBatches = [
    ScanBatch(location: derivedData, items: [item("/t/A", 300), item("/t/B", 100)]),
    ScanBatch(location: npm, items: [item("/t/npm", 50, location: npm)])
]

// MARK: - SmartScanViewModel

@MainActor
@Suite("SmartScanViewModel")
struct SmartScanViewModelTests {
    @Test func startsIdle() {
        let model = makeModel(batches: sampleBatches)
        #expect(model.phase == .idle)
        #expect(model.groups.isEmpty)
        #expect(model.selectedBytes == 0)
    }

    @Test func shiftRangeSelectAllAndDeselectWork() async throws {
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let old = CleanupItem(url: URL(fileURLWithPath: "/t/old"), locationID: derivedData.id, locationName: derivedData.name,
                              category: .xcode, bytes: 300, fileCount: 1, modificationDate: now.addingTimeInterval(-100 * 86_400))
        let mid = CleanupItem(url: URL(fileURLWithPath: "/t/mid"), locationID: derivedData.id, locationName: derivedData.name,
                              category: .xcode, bytes: 200, fileCount: 1, modificationDate: now.addingTimeInterval(-10 * 86_400))
        let fresh = CleanupItem(url: URL(fileURLWithPath: "/t/fresh"), locationID: derivedData.id, locationName: derivedData.name,
                                category: .xcode, bytes: 100, fileCount: 1, modificationDate: now)
        let items = [old, mid, fresh]
        let model = makeModel(batches: [ScanBatch(location: derivedData, items: items)])
        model.startScan()
        try await waitUntil { model.phase == .ready }

        // Shift-click range selects old -> fresh
        model.toggle(old, shiftHeld: false, in: items)
        model.toggle(fresh, shiftHeld: true, in: items)
        #expect(model.selection == Set(items.map(\.id)))

        model.clearSelection()
        model.selectStale(olderThanDays: 90, now: now)
        #expect(model.selection == [old.id])

        // Deselecting the last item closes confirmation sheet
        model.requestCleanup()
        #expect(model.isConfirmationPresented)
        model.deselect(old)
        #expect(model.selection.isEmpty)
        #expect(!model.isConfirmationPresented)
    }

    @Test func scanPopulatesGroupsSortedBySize() async throws {
        let model = makeModel(batches: sampleBatches)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        #expect(model.phase == .ready)
        #expect(model.groups.map(\.id) == ["xcode.derivedData", "node.npm"])
        #expect(model.totalBytes == 450)
        #expect(model.progress == 1)
        #expect(model.selection.isEmpty)   // nothing preselected
    }

    @Test func emptyBatchesProduceNoGroups() async throws {
        let model = makeModel(batches: [ScanBatch(location: npm, items: [])])
        model.startScan()
        try await waitUntil { model.phase == .ready }
        #expect(model.groups.isEmpty)
    }

    @Test func toggleAndGroupSelection() async throws {
        let model = makeModel(batches: sampleBatches)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        let group = model.groups[0]
        model.toggle(group.items[0])
        #expect(model.isSelected(group.items[0]))
        #expect(!model.isGroupFullySelected(group))
        #expect(model.selectedBytes == 300)
        model.setGroup(group, selected: true)
        #expect(model.isGroupFullySelected(group))
        #expect(model.selectedBytes == 400)
        model.setGroup(group, selected: false)
        #expect(model.selection.isEmpty)
        model.toggle(group.items[0]); model.toggle(group.items[0])
        #expect(model.selection.isEmpty)
        model.setGroup(group, selected: true)
        model.clearSelection()
        #expect(model.selection.isEmpty)
    }

    @Test func requestCleanupNeedsSelection() async throws {
        let model = makeModel(batches: sampleBatches)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.requestCleanup()
        #expect(!model.isConfirmationPresented)
        model.toggle(model.allItems[0])
        model.requestCleanup()
        #expect(model.isConfirmationPresented)
        model.cancelConfirmation()
        #expect(!model.isConfirmationPresented)
    }

    @Test func nothingIsRemovedWithoutConfirmationStep() async throws {
        let cleanup = FakeCleanup()
        let model = makeModel(batches: sampleBatches, cleanup: cleanup)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.toggle(model.allItems[0])
        await model.confirmCleanup()           // sheet was never presented
        #expect(cleanup.plans.isEmpty)
        #expect(model.phase == .ready)
    }

    @Test func confirmedCleanupSendsConfirmedPlanSavesHistoryAndUpdatesList() async throws {
        let cleanup = FakeCleanup()
        let history = FakeHistory()
        let model = makeModel(batches: sampleBatches, cleanup: cleanup, history: history)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        let a = model.groups[0].items[0]
        model.toggle(a)
        model.requestCleanup()
        await model.confirmCleanup()

        #expect(model.phase == .done)
        let plan = try #require(cleanup.plans.first)
        #expect(plan.items == [a])
        #expect(plan.confirmation?.confirmedItemIDs == [a.id])
        #expect(await history.saved.count == 1)
        #expect(model.lastReport?.bytesRecovered == 300)
        #expect(!model.allItems.contains(a))
        #expect(model.selection.isEmpty)
        #expect(model.historyError == nil)
        model.dismissResult()
        #expect(model.phase == .ready)
    }

    @Test func failedItemsStayInTheList() async throws {
        let cleanup = FakeCleanup()
        cleanup.failIDs = ["/t/A"]
        let model = makeModel(batches: sampleBatches, cleanup: cleanup)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.setGroup(model.groups[0], selected: true)
        model.requestCleanup()
        await model.confirmCleanup()
        #expect(model.allItems.map(\.id).contains("/t/A"))
        #expect(!model.allItems.map(\.id).contains("/t/B"))
        #expect(model.lastReport?.failedCount == 1)
        #expect(model.selection == ["/t/A"])
    }

    @Test func historyFailureIsSurfacedButCleanupStillCompletes() async throws {
        let history = FakeHistory()
        await history.setShouldFail(true)
        let model = makeModel(batches: sampleBatches, history: history)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.toggle(model.allItems[0])
        model.requestCleanup()
        await model.confirmCleanup()
        #expect(model.phase == .done)
        #expect(model.historyError != nil)
    }

    @Test func dismissResultReturnsToIdleWhenListEmpty() async throws {
        let model = makeModel(batches: [ScanBatch(location: npm, items: [item("/t/npm", 5, location: npm)])])
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.setGroup(model.groups[0], selected: true)
        model.requestCleanup()
        await model.confirmCleanup()
        model.dismissResult()
        #expect(model.phase == .idle)
    }

    @Test func cancelScanStopsAndReturnsToIdle() async throws {
        let model = SmartScanViewModel(scanEngine: NeverFinishingScanEngine(), cleanupEngine: FakeCleanup(),
                                       history: FakeHistory())
        model.startScan()
        #expect(model.phase == .scanning)
        model.cancelScan()
        #expect(model.phase == .idle)
    }

    @Test func rescanResetsState() async throws {
        let model = makeModel(batches: sampleBatches)
        model.startScan()
        try await waitUntil { model.phase == .ready }
        model.toggle(model.allItems[0])
        model.startScan()
        #expect(model.selection.isEmpty)
        try await waitUntil { model.phase == .ready }
        #expect(model.groups.count == 2)
    }

    @Test func scanGroupBytesSumItems() {
        let group = ScanGroup(location: npm, items: [item("/a", 1), item("/b", 2)])
        #expect(group.bytes == 3)
        #expect(group.id == "node.npm")
    }
}

// MARK: - HistoryViewModel

@MainActor
@Suite("HistoryViewModel")
struct HistoryViewModelTests {
    private func record(_ bytes: Int64) -> CleanupRecord {
        CleanupRecord(date: Date(), categoryNames: ["A"], itemCount: 1, bytesRecovered: bytes,
                      failedCount: 0, paths: ["/t/x"])
    }

    @Test func loadPopulatesRecordsAndTotal() async {
        let store = FakeHistory()
        await store.setStored([record(10), record(5)])
        let model = HistoryViewModel(store: store)
        await model.load()
        #expect(model.records.count == 2)
        #expect(model.totalBytes == 15)
        #expect(model.errorMessage == nil)
    }

    @Test func loadFailureSetsError() async {
        let store = FakeHistory()
        await store.setShouldFail(true)
        let model = HistoryViewModel(store: store)
        await model.load()
        #expect(model.errorMessage != nil)
    }

    @Test func clearEmptiesRecords() async {
        let store = FakeHistory()
        await store.setStored([record(10)])
        let model = HistoryViewModel(store: store)
        await model.load()
        await model.clear()
        #expect(model.records.isEmpty)
        #expect(model.totalBytes == 0)
    }

    @Test func clearFailureSetsError() async {
        let store = FakeHistory()
        await store.setStored([record(10)])
        let model = HistoryViewModel(store: store)
        await model.load()
        await store.setShouldFail(true)
        await model.clear()
        #expect(model.errorMessage == "Could not clear history.")
    }
}

// MARK: - Routing and formatting

@Suite("AppRoute and formatting")
struct RouteTests {
    @Test func everyRouteHasTitleSymbolAndPhase() {
        #expect(AppRoute.allCases.count == 8)
        for route in AppRoute.allCases {
            #expect(!route.title.isEmpty)
            #expect(!route.symbol.isEmpty)
            #expect(!route.plannedPhase.isEmpty)
        }
        #expect(Set(AppRoute.allCases.map(\.id)).count == 8)
    }

    @Test func byteFormatProducesReadableStrings() {
        #expect(ByteFormat.string(0).contains("0") || ByteFormat.string(0).contains("Zero"))
        #expect(ByteFormat.string(1_000_000_000).contains("GB"))
    }
}
