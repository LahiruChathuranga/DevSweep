import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

private final class StubScanRootsStore: ScanRootsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var _roots: [URL]
    var failWith: ScanRootError?

    init(_ roots: [URL] = []) { _roots = roots }

    var isCustomized: Bool { true }
    func roots() -> [URL] { lock.withLock { _roots } }
    func add(_ url: URL) throws {
        if let failWith { throw failWith }
        lock.withLock {
            if !_roots.contains(url) { _roots.append(url) }
        }
    }
    func remove(_ url: URL) {
        lock.withLock { _roots.removeAll { $0 == url } }
    }
}

private struct StubScanEngine: ScanEngine {
    let batches: [ScanBatch]
    var scannableCount: Int { batches.count }
    func scan() -> AsyncStream<ScanBatch> {
        AsyncStream { c in
            for b in batches { c.yield(b) }
            c.finish()
        }
    }
}

private struct StubCleanup: CleanupExecuting {
    func execute(_ plan: CleanupPlan, progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
}

private actor EmptyHistory: CleanupHistoryStoring {
    func save(_ report: CleanupReport) async throws -> CleanupRecord? { nil }
    func records() async throws -> [CleanupRecord] { [] }
    func totalBytesRecovered() async throws -> Int64 { 0 }
    func clear() async throws {}
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
}

@MainActor
@Suite("DevToolsViewModel")
struct DevToolsViewModelTests {
    @Test func addsRemovesAndReportsRootErrors() {
        let initial = URL(fileURLWithPath: "/Users/test/Projects")
        let added = URL(fileURLWithPath: "/Users/test/Code")
        let store = StubScanRootsStore([initial])
        let scan = SmartScanViewModel(scanEngine: StubScanEngine(batches: []),
                                      cleanupEngine: StubCleanup(),
                                      history: EmptyHistory())
        let model = DevToolsViewModel(scan: scan, rootsStore: store)

        #expect(model.roots == [initial])
        model.addRoot(added)
        #expect(model.roots == [initial, added])
        #expect(model.rootError == nil)

        store.failWith = .insideLibrary
        model.addRoot(URL(fileURLWithPath: "/Users/test/Library"))
        #expect(model.rootError != nil)

        model.removeRoot(initial)
        #expect(model.roots == [added])
        #expect(model.rootError == nil)
    }
}

@MainActor
@Suite("LargeFilesViewModel")
struct LargeFilesViewModelTests {
    @Test func filtersByKindAndUpdatesThresholdSetting() async throws {
        let video = CleanupItem(url: URL(fileURLWithPath: "/Users/test/Movies/a.mov"),
                                locationID: LargeFileScanner.locationID,
                                locationName: LargeFileKind.video.displayName,
                                category: .largeFiles, bytes: 300_000_000, fileCount: 1, modificationDate: nil)
        let dmg = CleanupItem(url: URL(fileURLWithPath: "/Users/test/Downloads/b.dmg"),
                              locationID: LargeFileScanner.locationID,
                              locationName: LargeFileKind.diskImage.displayName,
                              category: .largeFiles, bytes: 200_000_000, fileCount: 1, modificationDate: nil)

        let batch = ScanBatch(location: LargeFileScanner.location, items: [video, dmg])
        let scan = SmartScanViewModel(scanEngine: StubScanEngine(batches: [batch]),
                                      cleanupEngine: StubCleanup(),
                                      history: EmptyHistory())
        let settings = LargeFileSettings(minimumBytes: 100_000_000)
        let model = LargeFilesViewModel(scan: scan, settings: settings)

        scan.startScan()
        try await waitUntil { scan.phase == .ready }

        #expect(model.filteredItems.count == 2)
        #expect(model.filteredBytes == 500_000_000)
        #expect(model.availableKinds == [.video, .diskImage])

        model.selectedKind = .video
        #expect(model.filteredItems == [video])
        #expect(model.filteredBytes == 300_000_000)

        model.setThreshold(250_000_000)
        #expect(settings.minimumBytes == 250_000_000)
        #expect(model.selectedKind == nil)
    }
}
