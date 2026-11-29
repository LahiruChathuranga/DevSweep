import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

private struct FakeAnalytics: StorageAnalyzing {
    var usages: [LocationUsage]
    var locationCount: Int { usages.count }
    func volumeInfo() throws -> VolumeInfo {
        VolumeInfo(name: "Test", totalBytes: 1_000, availableBytes: 400)
    }
    func scanDevelopmentLocations() -> AsyncStream<LocationUsage> {
        AsyncStream { c in usages.forEach { c.yield($0) }; c.finish() }
    }
}

@MainActor
@Suite("OverviewViewModel")
struct OverviewViewModelTests {
    @Test func refreshPopulatesVolumeAndUsages() async throws {
        let location = DevLocation(id: "t", name: "t", category: .node, relativePath: "t",
                                   reclaimClass: .regenerable, summary: "")
        let usage = LocationUsage(location: location, bytes: 123, fileCount: 1, hadAccessErrors: false)
        let model = OverviewViewModel(analytics: FakeAnalytics(usages: [usage]))

        model.refresh()
        for _ in 0..<100 where model.phase != .finished { try await Task.sleep(for: .milliseconds(20)) }

        #expect(model.phase == .finished)
        #expect(model.volume?.usedBytes == 600)
        #expect(model.summary.potentialCleanupBytes == 123)
        #expect(model.progress == 1)
        #expect(model.lastScanDate != nil)
    }
}
