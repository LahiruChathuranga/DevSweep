import Testing
import Foundation
@testable import DevSweepKit

private func collect(_ service: SmartScanService) async -> [ScanBatch] {
    var batches: [ScanBatch] = []
    for await batch in service.scan() { batches.append(batch) }
    return batches
}

@Suite("SmartScanService")
struct SmartScanTests {
    @Test func childrenModeCreatesOneItemPerChild() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/DerivedData/A/f", bytes: 100_000)
        try box.write("Library/Developer/Xcode/DerivedData/B/f", bytes: 300_000)
        let batches = await collect(SmartScanService(homeDirectory: box.home))
        let batch = try #require(batches.first { $0.location.id == "xcode.derivedData" })
        #expect(batch.items.map(\.displayName) == ["B", "A"])  // largest first
        #expect(batch.items.allSatisfy { $0.category == .xcode && $0.locationID == "xcode.derivedData" })
        #expect(batch.items[0].bytes >= 300_000)
        #expect(batch.items[0].fileCount == 1)
    }

    @Test func skipsSymlinksDSStoreAndEmptyChildren() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/DerivedData/Real/f", bytes: 50_000)
        try box.write("Library/Developer/Xcode/DerivedData/.DS_Store", bytes: 6_000)
        try box.makeDirectory("Library/Developer/Xcode/DerivedData/Empty")
        let outside = try box.write("Projects/big.bin", bytes: 200_000).deletingLastPathComponent()
        try FileManager.default.createSymbolicLink(
            at: box.home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Link"),
            withDestinationURL: outside)
        let batches = await collect(SmartScanService(homeDirectory: box.home))
        let batch = try #require(batches.first { $0.location.id == "xcode.derivedData" })
        #expect(batch.items.map(\.displayName) == ["Real"])
    }

    @Test func wholeModeCreatesSingleItem() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write(".npm/_cacache/a", bytes: 40_000)
        try box.write(".npm/_cacache/b", bytes: 60_000)
        let batches = await collect(SmartScanService(homeDirectory: box.home))
        let batch = try #require(batches.first { $0.location.id == "node.npm" })
        #expect(batch.items.count == 1)
        #expect(batch.items[0].url.path == box.home.appendingPathComponent(".npm").path)
        #expect(batch.items[0].bytes >= 100_000)
        #expect(batch.items[0].fileCount == 2)
    }

    @Test func neverOffersReviewRequiredLocations() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/Archives/App.xcarchive/f", bytes: 80_000)
        try box.write(".ollama/models/m", bytes: 80_000)
        try box.write(".npm/x", bytes: 10_000)
        let service = SmartScanService(homeDirectory: box.home)
        let batches = await collect(service)
        let ids = Set(batches.map(\.location.id))
        #expect(!ids.contains("xcode.archives"))
        #expect(!ids.contains("ai.ollama"))
        #expect(batches.count == service.scannableCount)
        #expect(DevLocationCatalog.all.filter { $0.reclaimClass == .regenerable }.count == service.scannableCount)
    }

    @Test func missingLocationsYieldEmptyBatches() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let batches = await collect(SmartScanService(homeDirectory: box.home))
        #expect(!batches.isEmpty)
        #expect(batches.allSatisfy { $0.items.isEmpty })
    }

    @Test func itemsPassSafetyGuardValidation() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/DerivedData/A/f", bytes: 10_000)
        try box.write("Library/Developer/Xcode/iOS DeviceSupport/17.0/f", bytes: 10_000)
        try box.write(".npm/x", bytes: 10_000)
        try box.write(".gradle/caches/x", bytes: 10_000)
        let batches = await collect(SmartScanService(homeDirectory: box.home))
        let guardRail = SafetyGuard(homeDirectory: box.home)
        let items = batches.flatMap(\.items)
        #expect(items.count == 4)
        for item in items { _ = try guardRail.validate(item) }
    }

    @Test func scanDoesNotModifyFiles() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let file = try box.write("Library/Developer/Xcode/DerivedData/A/f", bytes: 10_000)
        _ = await collect(SmartScanService(homeDirectory: box.home))
        #expect(box.exists(file))
    }

    @Test func itemsHelperRespectsCustomLocations() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("custom/a", bytes: 20_000)
        let location = DevLocation(id: "custom", name: "Custom", category: .python, relativePath: "custom",
                                   reclaimClass: .regenerable, summary: "")
        let items = await SmartScanService.items(for: location, home: box.home, fileSystem: LocalFileSystemService())
        #expect(items.count == 1)
        #expect(items[0].category == .python)
    }
}

@Suite("Models")
struct CleanupModelTests {
    @Test func itemIDIsPathAndDisplayNameIsLastComponent() {
        let item = TestSandbox.item(URL(fileURLWithPath: "/tmp/x/Proj"))
        #expect(item.id == "/tmp/x/Proj")
        #expect(item.displayName == "Proj")
    }

    @Test func planConfirmationCoversExactlyItsItems() {
        let a = TestSandbox.item(URL(fileURLWithPath: "/tmp/a"), bytes: 3)
        let b = TestSandbox.item(URL(fileURLWithPath: "/tmp/b"), bytes: 4)
        let plan = CleanupPlan(items: [a, b])
        #expect(plan.confirmation == nil)
        #expect(plan.totalBytes == 7)
        let date = Date(timeIntervalSince1970: 5)
        let confirmed = plan.confirmed(at: date)
        #expect(confirmed.confirmation?.confirmedItemIDs == ["/tmp/a", "/tmp/b"])
        #expect(confirmed.confirmation?.date == date)
        #expect(confirmed.items == plan.items)
    }

    @Test func reportAggregates() {
        let a = TestSandbox.item(URL(fileURLWithPath: "/tmp/a"), bytes: 10)
        let b = TestSandbox.item(URL(fileURLWithPath: "/tmp/b"), bytes: 20)
        let c = TestSandbox.item(URL(fileURLWithPath: "/tmp/c"), bytes: 40)
        let d = TestSandbox.item(URL(fileURLWithPath: "/tmp/d"), bytes: 80)
        let report = CleanupReport(date: Date(), results: [
            CleanupItemResult(item: a, outcome: .trashed),
            CleanupItemResult(item: b, outcome: .failed("x")),
            CleanupItemResult(item: c, outcome: .rejected(.notFound)),
            CleanupItemResult(item: d, outcome: .trashed)
        ])
        #expect(report.trashedCount == 2)
        #expect(report.bytesRecovered == 90)
        #expect(report.failedCount == 1)
        #expect(report.rejectedCount == 1)
        #expect(report.trashedItems == [a, d])
    }

    @Test func devLocationDefaultsToWholeMode() {
        let location = DevLocation(id: "i", name: "n", category: .node, relativePath: "p",
                                   reclaimClass: .regenerable, summary: "")
        #expect(location.itemMode == .whole)
    }

    @Test func catalogMarksPerProjectLocationsAsChildren() {
        let children = DevLocationCatalog.all.filter { $0.itemMode == .children }.map(\.id)
        #expect(Set(children) == ["xcode.derivedData", "xcode.deviceSupport", "xcode.watchDeviceSupport"])
    }

    @Test func summaryLockedProperties() {
        func usage(_ cls: ReclaimClass, _ bytes: Int64, err: Bool = false) -> LocationUsage {
            LocationUsage(location: DevLocation(id: "\(bytes)", name: "n", category: .node, relativePath: "p",
                                                reclaimClass: cls, summary: ""),
                          bytes: bytes, fileCount: 1, hadAccessErrors: err)
        }
        let summary = StorageSummary(usages: [usage(.regenerable, 10), usage(.reviewRequired, 5, err: true)])
        #expect(summary.developmentBytes == 15)
        #expect(summary.potentialCleanupBytes == 10)
        #expect(summary.reviewRequiredBytes == 5)
        #expect(summary.hasAccessErrors)
        #expect(StorageCategory.xcode.displayName == "Xcode")
        #expect(StorageCategory.allCases.allSatisfy { !$0.displayName.isEmpty })
        #expect(VolumeInfo(name: "x", totalBytes: 10, availableBytes: 25).usedBytes == 0)
    }
}
