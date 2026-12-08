import Foundation
import Testing
@testable import DevSweepKit

@Suite("DuplicateScanner and Guard")
struct DuplicateTests {
    @Test func scannerFindsExactDuplicatesAndSkipsUniqueOrProtectedFiles() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let payloadA = Data((0..<8_192).map { UInt8($0 % 251) })
        let payloadB = Data((0..<8_192).map { UInt8(($0 + 7) % 251) }) // same size, different content

        let copy1 = box.home.appendingPathComponent("Downloads/report.pdf")
        let copy2 = box.home.appendingPathComponent("Desktop/report-copy.pdf")
        let uniqueSameSize = box.home.appendingPathComponent("Documents/different.pdf")
        let libraryCopy = box.home.appendingPathComponent("Library/Caches/report.pdf")

        for url in [copy1, copy2, uniqueSameSize, libraryCopy] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try payloadA.write(to: copy1)
        try payloadA.write(to: copy2)
        try payloadB.write(to: uniqueSameSize)
        try payloadA.write(to: libraryCopy)

        let settings = DuplicateSettings(minimumBytes: 1_000)
        let scanner = DuplicateScanner(home: box.home, rootsProvider: { [box.home] }, settings: settings)

        var batches: [ScanBatch] = []
        for await batch in scanner.scan() { batches.append(batch) }

        #expect(batches.count == 1)
        let foundPaths = Set(batches[0].items.map { $0.url.resolvingSymlinksInPath().path })
        #expect(foundPaths == Set([copy1, copy2].map { $0.resolvingSymlinksInPath().path }))

        let validator = DuplicateFileGuard(rootsProvider: { [box.home] })
        for item in batches[0].items {
            _ = try validator.validate(item)
        }
    }

    @Test func guardRejectsSymlinksDirectoriesHiddenLibraryAndWrongLocation() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let file = try box.write("Downloads/dup.bin", bytes: 2_000)
        let dir = try box.makeDirectory("Downloads/Folder")
        let libFile = try box.write("Library/dup.bin", bytes: 2_000)
        let sym = box.home.appendingPathComponent("Downloads/link.bin")
        try FileManager.default.createSymbolicLink(at: sym, withDestinationURL: file)

        let validator = DuplicateFileGuard(rootsProvider: { [box.home] })
        func item(_ url: URL, id: String = "duplicate.abcdef1234") -> CleanupItem {
            TestSandbox.item(url, location: id, name: "Duplicate", category: .largeFiles, bytes: 2_000)
        }

        _ = try validator.validate(item(file))
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(dir)) }
        #expect(throws: SafetyViolation.isSymbolicLink) { try validator.validate(item(sym)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(libFile)) }
        #expect(throws: SafetyViolation.locationNotAllowed) { try validator.validate(item(file, id: "other")) }
    }

    @Test func endToEndRealTrashRemovesDuplicateAndNodeModulesLeavingOriginalsIntact() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let root = try box.makeDirectory("Projects")
        let sourceFile = try box.write("Projects/demo/index.ts", bytes: 500)
        try box.write("Projects/demo/package.json", bytes: 40)
        _ = try box.write("Projects/demo/node_modules/pkg/a.js", bytes: 4_000)

        let payload = Data(repeating: 0xAB, count: 6_000)
        let original = box.home.appendingPathComponent("Projects/original.bin")
        let duplicate = box.home.appendingPathComponent("Projects/duplicate.bin")
        try payload.write(to: original)
        try payload.write(to: duplicate)

        let artifactScanner = ProjectArtifactScanner(rootsProvider: { [root] })
        var artifacts: [CleanupItem] = []
        for await batch in artifactScanner.scan() { artifacts.append(contentsOf: batch.items) }
        #expect(artifacts.count == 1)

        let dupScanner = DuplicateScanner(home: box.home, rootsProvider: { [root] },
                                          settings: DuplicateSettings(minimumBytes: 1_000))
        var dupBatches: [ScanBatch] = []
        for await batch in dupScanner.scan() { dupBatches.append(batch) }
        #expect(dupBatches.count == 1)
        let extraCopy = dupBatches[0].items.last!

        // Use real FileManagerTrasher and clean up the trashed URLs afterward so the user's Trash stays clean.
        final class CleanupTrasher: Trashing, @unchecked Sendable {
            private let real = FileManagerTrasher()
            private let lock = NSLock()
            private var _trashedURLs: [URL] = []
            var trashedURLs: [URL] { lock.withLock { _trashedURLs } }
            func moveToTrash(_ url: URL) throws -> URL? {
                let dest = try real.moveToTrash(url)
                if let dest { lock.withLock { _trashedURLs.append(dest) } }
                return dest
            }
        }

        let trasher = CleanupTrasher()
        defer {
            for url in trasher.trashedURLs { try? FileManager.default.removeItem(at: url) }
        }

        let validator = CompositeValidator([
            ProjectArtifactGuard(home: box.home, rootsProvider: { [root] }),
            DuplicateFileGuard(rootsProvider: { [root] })
        ])
        let engine = CleanupEngine(safetyGuard: validator, trasher: trasher)
        let report = await engine.execute(CleanupPlan(items: [artifacts[0], extraCopy]).confirmed())

        #expect(report.trashedCount == 2)
        #expect(report.failedCount == 0)
        #expect(trasher.trashedURLs.count == 2)
        #expect(box.exists(sourceFile))
        #expect(box.exists(original))
        #expect(!box.exists(artifacts[0].url))
        #expect(!box.exists(extraCopy.url))
    }
}

@Suite("Simulator Runtime Deletion")
struct RuntimeDeletionTests {
    private actor StubRunner: ProcessRunning {
        var responses: [[String]: ProcessOutput] = [:]
        var invocations: [[String]] = []

        func set(_ args: [String], output: ProcessOutput) { responses[args] = output }

        func run(executable: URL, arguments: [String]) async throws -> ProcessOutput {
            invocations.append(arguments)
            return responses[arguments] ?? ProcessOutput(status: 0, stdout: Data(), stderr: "")
        }
    }

    @Test func simctlCommandValidatesRuntimeUUID() throws {
        let valid = "11111111-1111-1111-1111-111111111111"
        let cmd = try SimctlCommand.deleteRuntime(identifier: valid)
        #expect(cmd.arguments == ["simctl", "runtime", "delete", valid])

        #expect(throws: SafetyViolation.invalidIdentifier) {
            try SimctlCommand.deleteRuntime(identifier: "not-a-uuid; rm -rf /")
        }
    }

    @Test func deleteRuntimesDeletesOnlyConfirmedDeletableRuntimes() async {
        let deletableID = "11111111-1111-1111-1111-111111111111"
        let protectedID = "22222222-2222-2222-2222-222222222222"
        let json = """
        {
          "\(deletableID)": {
            "identifier": "\(deletableID)",
            "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
            "version": "17.5", "build": "21F79", "sizeBytes": 5000, "deletable": true
          },
          "\(protectedID)": {
            "identifier": "\(protectedID)",
            "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
            "version": "26.0", "build": "23A1", "sizeBytes": 9000, "deletable": false
          }
        }
        """
        let runner = StubRunner()
        await runner.set(["simctl", "runtime", "list", "-j"],
                         output: ProcessOutput(status: 0, stdout: Data(json.utf8), stderr: ""))

        let service = SimulatorService(runner: runner)
        let r1 = SimulatorRuntime(identifier: deletableID, runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
                                  version: "17.5", build: "21F79", sizeBytes: 5000, deletable: true, lastUsedAt: nil)
        let r2 = SimulatorRuntime(identifier: protectedID, runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
                                  version: "26.0", build: "23A1", sizeBytes: 9000, deletable: false, lastUsedAt: nil)

        let confirmation = CleanupConfirmation(date: Date(), confirmedItemIDs: [r1.cleanupID, r2.cleanupID])
        let report = await service.deleteRuntimes([r1, r2], confirmation: confirmation)

        #expect(report.removedCount == 1)
        #expect(report.rejectedCount == 1)
        #expect(report.bytesRecovered == 5000)
        let calls = await runner.invocations
        #expect(calls.contains(["simctl", "runtime", "delete", deletableID]))
        #expect(!calls.contains(["simctl", "runtime", "delete", protectedID]))
    }
}
