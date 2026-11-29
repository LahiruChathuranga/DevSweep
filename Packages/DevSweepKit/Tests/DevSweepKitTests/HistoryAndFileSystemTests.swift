import Testing
import Foundation
@testable import DevSweepKit

private func report(date: Date = Date(), trashed: [(String, Int64, String)], failed: Int = 0) -> CleanupReport {
    var results = trashed.map { path, bytes, location in
        CleanupItemResult(item: TestSandbox.item(URL(fileURLWithPath: path), name: location, bytes: bytes),
                          outcome: .trashed)
    }
    for i in 0..<failed {
        results.append(CleanupItemResult(item: TestSandbox.item(URL(fileURLWithPath: "/tmp/f\(i)")),
                                         outcome: .failed("x")))
    }
    return CleanupReport(date: date, results: results)
}

@Suite("CleanupHistoryStore")
struct CleanupHistoryStoreTests {
    @Test func savesAndReadsRecord() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        let saved = try await store.save(report(trashed: [("/tmp/a", 100, "DerivedData"), ("/tmp/b", 50, "npm Cache")]))
        let record = try #require(saved)
        #expect(record.itemCount == 2)
        #expect(record.bytesRecovered == 150)
        #expect(record.categoryNames == ["DerivedData", "npm Cache"])
        #expect(record.paths == ["/tmp/a", "/tmp/b"])
        let all = try await store.records()
        #expect(all == [record])
    }

    @Test func recordsAreNewestFirst() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        try await store.save(report(date: Date(timeIntervalSince1970: 100), trashed: [("/tmp/a", 1, "A")]))
        try await store.save(report(date: Date(timeIntervalSince1970: 300), trashed: [("/tmp/b", 2, "B")]))
        try await store.save(report(date: Date(timeIntervalSince1970: 200), trashed: [("/tmp/c", 3, "C")]))
        let dates = try await store.records().map(\.date.timeIntervalSince1970)
        #expect(dates == [300, 200, 100])
    }

    @Test func totalBytesSumsAllRecords() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        #expect(try await store.totalBytesRecovered() == 0)
        try await store.save(report(trashed: [("/tmp/a", 100, "A")]))
        try await store.save(report(trashed: [("/tmp/b", 25, "B")]))
        #expect(try await store.totalBytesRecovered() == 125)
    }

    @Test func emptyReportIsNotRecorded() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        let saved = try await store.save(CleanupReport(date: Date(), results: []))
        #expect(saved == nil)
        #expect(try await store.records().isEmpty)
    }

    @Test func allFailedReportIsRecordedWithFailureCount() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        let saved = try #require(try await store.save(report(trashed: [], failed: 2)))
        #expect(saved.itemCount == 0)
        #expect(saved.failedCount == 2)
        #expect(saved.bytesRecovered == 0)
    }

    @Test func clearRemovesEverything() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        try await store.save(report(trashed: [("/tmp/a", 100, "A")]))
        try await store.clear()
        #expect(try await store.records().isEmpty)
        #expect(try await store.totalBytesRecovered() == 0)
    }
}

@Suite("FileSystem additions")
struct FileSystemAdditionTests {
    @Test func hardLinkedFilesAreCountedOnce() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let original = try box.write("store/a.bin", bytes: 200_000)
        try FileManager.default.createDirectory(at: box.home.appendingPathComponent("proj"),
                                                withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: original, to: box.home.appendingPathComponent("proj/a.bin"))
        let single = try await LocalFileSystemService().allocatedSize(of: box.home.appendingPathComponent("store"))
        let both = try await LocalFileSystemService().allocatedSize(of: box.home)
        #expect(both.bytes == single.bytes)
        #expect(both.fileCount == 2)
    }

    @Test func distinctFilesWithSameSizeAreBothCounted() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("a.bin", bytes: 100_000)
        try box.write("b.bin", bytes: 100_000)
        let result = try await LocalFileSystemService().allocatedSize(of: box.home)
        #expect(result.bytes >= 200_000)
    }

    @Test func contentsOfDirectoryReportsKindsAndHidden() throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.write("dir/file.txt")
        try box.write("dir/.hidden")
        try box.makeDirectory("dir/sub")
        try FileManager.default.createSymbolicLink(
            at: box.home.appendingPathComponent("dir/link"), withDestinationURL: box.home.appendingPathComponent("dir/sub"))
        let entries = try LocalFileSystemService().contentsOfDirectory(at: box.home.appendingPathComponent("dir"))
        let byName = Dictionary(uniqueKeysWithValues: entries.map { ($0.url.lastPathComponent, $0) })
        #expect(Set(byName.keys) == ["file.txt", ".hidden", "sub", "link"])
        #expect(byName["sub"]?.isDirectory == true)
        #expect(byName["file.txt"]?.isDirectory == false)
        #expect(byName["link"]?.isSymbolicLink == true)
        #expect(byName["file.txt"]?.isSymbolicLink == false)
        #expect(byName["file.txt"]?.modificationDate != nil)
    }

    @Test func contentsOfMissingDirectoryThrows() {
        #expect(throws: (any Error).self) {
            try LocalFileSystemService().contentsOfDirectory(at: URL(fileURLWithPath: "/no/such/dir-\(UUID())"))
        }
    }

    @Test func itemExistsDistinguishesPresentAndMissing() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let file = try box.write("x")
        #expect(LocalFileSystemService().itemExists(at: file))
        #expect(!LocalFileSystemService().itemExists(at: box.home.appendingPathComponent("nope")))
    }
}
