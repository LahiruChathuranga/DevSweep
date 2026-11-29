import Testing
import Foundation
@testable import DevSweepKit

private func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("DevSweepTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func writeFile(_ url: URL, bytes: Int) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    try Data(repeating: 0xAB, count: bytes).write(to: url)
}

@Suite("LocalFileSystemService")
struct FileSystemServiceTests {
    @Test func sizesDirectoryTreeAtLeastLogicalSize() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeFile(root.appendingPathComponent("a.bin"), bytes: 100_000)
        try writeFile(root.appendingPathComponent("sub/b.bin"), bytes: 250_000)
        try writeFile(root.appendingPathComponent("sub/deep/.hidden"), bytes: 10_000)

        let result = try await LocalFileSystemService().allocatedSize(of: root)
        #expect(result.fileCount == 3)
        #expect(result.bytes >= 360_000)          // allocated >= logical
        #expect(result.bytes < 360_000 + 3 * 65_536) // but not wildly larger
        #expect(!result.hadAccessErrors)
    }

    @Test func missingPathThrowsNotFound() async {
        let url = URL(fileURLWithPath: "/definitely/not/here-\(UUID().uuidString)")
        await #expect(throws: FileSystemError.notFound) {
            try await LocalFileSystemService().allocatedSize(of: url)
        }
    }

    @Test func singleFileIsMeasured() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("one.bin")
        try writeFile(file, bytes: 50_000)
        let result = try await LocalFileSystemService().allocatedSize(of: file)
        #expect(result.fileCount == 1)
        #expect(result.bytes >= 50_000)
    }

    @Test func symlinkedDirectoriesAreNotFollowed() async throws {
        let root = try makeTempDir()
        let outside = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        try writeFile(outside.appendingPathComponent("big.bin"), bytes: 500_000)
        try writeFile(root.appendingPathComponent("small.bin"), bytes: 1_000)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"), withDestinationURL: outside)

        let result = try await LocalFileSystemService().allocatedSize(of: root)
        #expect(result.bytes < 400_000)
    }

    @Test func cancellationIsHonoured() async throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 0..<1200 { try writeFile(root.appendingPathComponent("f\(i).bin"), bytes: 10) }

        let task = Task { try await LocalFileSystemService().allocatedSize(of: root) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func volumeInfoIsPlausible() throws {
        let info = try LocalFileSystemService().volumeInfo(for: URL(fileURLWithPath: "/"))
        #expect(info.totalBytes > 0)
        #expect(info.availableBytes > 0)
        #expect(info.usedBytes + info.availableBytes == info.totalBytes)
    }
}

@Suite("StorageAnalyticsService")
struct StorageAnalyticsTests {
    @Test func scansOnlyExistingLocationsAndSums() async throws {
        let home = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeFile(home.appendingPathComponent(".npm/x.bin"), bytes: 100_000)
        try writeFile(home.appendingPathComponent(".ollama/models/m.bin"), bytes: 200_000)

        let service = StorageAnalyticsService(homeDirectory: home)
        var usages: [LocationUsage] = []
        for await usage in service.scanDevelopmentLocations() { usages.append(usage) }

        #expect(Set(usages.map(\.id)) == ["node.npm", "ai.ollama"])
        let summary = StorageSummary(usages: usages)
        #expect(summary.developmentBytes >= 300_000)
        // npm cache is regenerable; Ollama models require review and must not count as potential.
        let npm = usages.first { $0.id == "node.npm" }!.bytes
        #expect(summary.potentialCleanupBytes == npm)
        #expect(summary.reviewRequiredBytes == usages.first { $0.id == "ai.ollama" }!.bytes)
    }

    @Test func categoryTotalsAreSortedDescending() {
        func usage(_ id: String, _ cat: StorageCategory, _ bytes: Int64) -> LocationUsage {
            LocationUsage(location: DevLocation(id: id, name: id, category: cat, relativePath: id,
                                                reclaimClass: .regenerable, summary: ""),
                          bytes: bytes, fileCount: 1, hadAccessErrors: false)
        }
        let summary = StorageSummary(usages: [usage("a", .node, 10), usage("b", .xcode, 50),
                                              usage("c", .node, 20), usage("d", .python, 0)])
        let totals = summary.categoryTotals
        #expect(totals.map(\.category) == [.xcode, .node])
        #expect(totals.map(\.bytes) == [50, 30])
    }

    @Test func catalogIDsAreUniqueAndRelative() {
        let ids = DevLocationCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(DevLocationCatalog.all.allSatisfy { !$0.relativePath.hasPrefix("/") && !$0.relativePath.contains("..") })
    }
}
