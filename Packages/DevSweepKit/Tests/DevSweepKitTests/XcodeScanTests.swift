import Testing
import Foundation
@testable import DevSweepKit

private func xcodeLocations() -> [DevLocation] { DevLocationCatalog.all.filter { $0.category == .xcode } }
private let both: Set<ReclaimClass> = [.regenerable, .reviewRequired]

private func collect(_ service: SmartScanService) async -> [ScanBatch] {
    var batches: [ScanBatch] = []
    for await batch in service.scan() { batches.append(batch) }
    return batches
}

@Suite("Xcode scanning")
struct XcodeScanTests {
    @Test func findsArchivesTwoLevelsDown() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/Archives/2026-01-01/App 1.xcarchive/Info.plist", bytes: 30_000)
        try box.write("Library/Developer/Xcode/Archives/2026-01-02/App 2.xcarchive/Info.plist", bytes: 60_000)
        let service = SmartScanService(homeDirectory: box.home, locations: xcodeLocations(), includedClasses: both)
        let batch = try #require(await collect(service).first { $0.location.id == "xcode.archives" })
        #expect(batch.items.map(\.displayName) == ["App 2.xcarchive", "App 1.xcarchive"])
        #expect(batch.items.allSatisfy { $0.locationID == "xcode.archives" })
    }

    @Test func ignoresNonXcarchiveEntriesAndSymlinksInArchives() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive/f", bytes: 30_000)
        try box.write("Library/Developer/Xcode/Archives/2026-01-01/notes.txt", bytes: 30_000)
        try box.write("Library/Developer/Xcode/Archives/loose.xcarchive/f", bytes: 30_000)   // wrong depth
        let outside = try box.makeDirectory("Projects/Real.xcarchive")
        try box.write("Projects/Real.xcarchive/f", bytes: 99_000)
        try FileManager.default.createSymbolicLink(
            at: box.home.appendingPathComponent("Library/Developer/Xcode/Archives/2026-01-01/Link.xcarchive"),
            withDestinationURL: outside)
        let service = SmartScanService(homeDirectory: box.home, locations: xcodeLocations(), includedClasses: both)
        let batch = try #require(await collect(service).first { $0.location.id == "xcode.archives" })
        #expect(batch.items.map(\.displayName) == ["App.xcarchive"])
    }

    @Test func smartScanDefaultNeverIncludesArchives() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive/f", bytes: 30_000)
        let ids = Set(await collect(SmartScanService(homeDirectory: box.home)).map(\.location.id))
        #expect(!ids.contains("xcode.archives"))
    }

    @Test func includedClassesControlsScannableCount() {
        let regenerable = SmartScanService(locations: xcodeLocations())
        let withReview = SmartScanService(locations: xcodeLocations(), includedClasses: both)
        #expect(withReview.scannableCount == regenerable.scannableCount + 1)   // + Archives
    }

    @Test func scansWatchOSDeviceSupportPerVersion() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/watchOS DeviceSupport/11.0 (22R1)/s", bytes: 40_000)
        let service = SmartScanService(homeDirectory: box.home, locations: xcodeLocations(), includedClasses: both)
        let batch = try #require(await collect(service).first { $0.location.id == "xcode.watchDeviceSupport" })
        #expect(batch.items.map(\.displayName) == ["11.0 (22R1)"])
    }

    @Test func everyXcodeScanItemPassesTheXcodeGuard() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive/f", bytes: 30_000)
        try box.write("Library/Developer/Xcode/DerivedData/P/f", bytes: 30_000)
        try box.write("Library/Developer/Xcode/iOS DeviceSupport/17.0/f", bytes: 30_000)
        try box.write("Library/Caches/org.swift.swiftpm/f", bytes: 30_000)
        let service = SmartScanService(homeDirectory: box.home, locations: xcodeLocations(), includedClasses: both)
        let guardRail = SafetyGuard(homeDirectory: box.home, locations: xcodeLocations(), allowedClasses: both)
        let items = await collect(service).flatMap(\.items)
        #expect(items.count == 4)
        for item in items { _ = try guardRail.validate(item) }
    }
}

@Suite("SafetyGuard with review-required opt-in")
struct SafetyGuardArchiveTests {
    private func guardRail(_ box: TestSandbox) -> SafetyGuard {
        SafetyGuard(homeDirectory: box.home, locations: xcodeLocations(), allowedClasses: both)
    }
    private func archiveItem(_ url: URL) -> CleanupItem {
        TestSandbox.item(url, location: "xcode.archives", name: "Archives")
    }

    @Test func defaultGuardStillRejectsArchives() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let archive = try box.write("Library/Developer/Xcode/Archives/2026-01-01/A.xcarchive/f").deletingLastPathComponent()
        #expect(throws: SafetyViolation.locationNotAllowed) {
            try SafetyGuard(homeDirectory: box.home).validate(archiveItem(archive))
        }
    }

    @Test func optInGuardAllowsArchiveAtExactDepth() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let archive = try box.write("Library/Developer/Xcode/Archives/2026-01-01/A.xcarchive/f").deletingLastPathComponent()
        _ = try guardRail(box).validate(archiveItem(archive))
    }

    @Test func rejectsWrongDepthExtensionAndRoot() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let day = try box.makeDirectory("Library/Developer/Xcode/Archives/2026-01-01")
        let inner = try box.write("Library/Developer/Xcode/Archives/2026-01-01/A.xcarchive/Products/x").deletingLastPathComponent()
        let notArchive = try box.write("Library/Developer/Xcode/Archives/2026-01-01/readme.txt")
        let root = box.home.appendingPathComponent("Library/Developer/Xcode/Archives")
        for url in [day, inner, notArchive, root] {
            #expect(throws: SafetyViolation.outsideAllowedRoot) { try guardRail(box).validate(archiveItem(url)) }
        }
    }

    @Test func optInIsScopedToXcodeLocations() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let models = try box.write(".ollama/models/m").deletingLastPathComponent()
        let item = TestSandbox.item(models, location: "ai.ollama", name: "Ollama", category: .aiModels)
        #expect(throws: SafetyViolation.locationNotAllowed) { try guardRail(box).validate(item) }
        let sim = try box.makeDirectory("Library/Developer/CoreSimulator/Devices/x")
        #expect(throws: SafetyViolation.locationNotAllowed) {
            try guardRail(box).validate(TestSandbox.item(sim, location: "sim.coreSimulator"))
        }
    }

    @Test func engineTrashesArchiveWithOptInGuard() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let archive = try box.write("Library/Developer/Xcode/Archives/2026-01-01/A.xcarchive/f").deletingLastPathComponent()
        let trasher = FakeTrasher()
        let engine = CleanupEngine(safetyGuard: guardRail(box), trasher: trasher)
        let report = await engine.execute(CleanupPlan(items: [archiveItem(archive)]).confirmed(), progress: nil)
        #expect(report.trashedCount == 1)
        #expect(trasher.trashed.map(\.path) == [archive.path])
    }

    @Test func grandchildrenAndModeDefaultsInCatalog() {
        let archives = DevLocationCatalog.all.first { $0.id == "xcode.archives" }
        #expect(archives?.itemMode == .grandchildren)
        #expect(archives?.requiredPathExtension == "xcarchive")
        #expect(archives?.reclaimClass == .reviewRequired)
        #expect(DevLocationCatalog.all.filter { $0.itemMode == .children }.map(\.id).sorted()
                == ["xcode.derivedData", "xcode.deviceSupport", "xcode.watchDeviceSupport"])
    }
}
