import Foundation
import Testing
@testable import DevSweepKit

@Suite("WidgetSnapshot and Store")
struct WidgetSnapshotTests {
    @Test func healthLevelRespondsToCapacityAndThreshold() {
        let healthy = WidgetSnapshot(
            volumeName: "Macintosh HD", totalBytes: 500_000_000_000, availableBytes: 200_000_000_000,
            developmentBytes: 50_000_000_000, potentialCleanupBytes: 10_000_000_000,
            reviewRequiredBytes: 40_000_000_000, topCategories: [], totalRecoveredBytes: 0,
            lastScanDate: nil, warningThresholdBytes: 25_000_000_000
        )
        #expect(healthy.healthLevel == .healthy)

        let warning = healthy.withLiveVolume(
            VolumeInfo(name: "Macintosh HD", totalBytes: 500_000_000_000, availableBytes: 80_000_000_000)
        )
        #expect(warning.healthLevel == .warning)

        let critical = healthy.withLiveVolume(
            VolumeInfo(name: "Macintosh HD", totalBytes: 500_000_000_000, availableBytes: 8_000_000_000)
        )
        #expect(critical.healthLevel == .critical)
    }

    @Test func storeRoundTripsSnapshotToDisk() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let url = box.home.appendingPathComponent("widget/snapshot.json")
        let store = WidgetSnapshotStore(fileURL: url)
        let original = WidgetSnapshot(
            volumeName: "Macintosh HD", totalBytes: 512_000_000_000, availableBytes: 90_000_000_000,
            developmentBytes: 120_000_000_000, potentialCleanupBytes: 45_000_000_000,
            reviewRequiredBytes: 75_000_000_000,
            topCategories: [WidgetCategorySlice(id: "xcode", name: "Xcode", bytes: 56_000_000_000)],
            totalRecoveredBytes: 10_000_000_000,
            lastScanDate: Date(timeIntervalSince1970: 1_700_000_000),
            warningThresholdBytes: 25_000_000_000
        )

        try store.save(original)
        let loaded = store.load()
        #expect(loaded == original)
    }
}
