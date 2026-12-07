import Foundation
import Testing
@testable import DevSweepKit

@Suite("LargeFileScanner and Guard")
struct LargeFileTests {
    @Test func kindClassificationMatchesKnownExtensions() {
        #expect(LargeFileKind.kind(forExtension: "MOV") == .video)
        #expect(LargeFileKind.kind(forExtension: "mp3") == .audio)
        #expect(LargeFileKind.kind(forExtension: "heic") == .image)
        #expect(LargeFileKind.kind(forExtension: "zip") == .archive)
        #expect(LargeFileKind.kind(forExtension: "dmg") == .diskImage)
        #expect(LargeFileKind.kind(forExtension: "pdf") == .document)
        #expect(LargeFileKind.kind(forExtension: "ipa") == .developer)
        #expect(LargeFileKind.kind(forExtension: "gguf") == .aiModel)
        #expect(LargeFileKind.kind(forExtension: "unknownext") == .other)
    }

    @Test func scannerFindsLargeRegularFilesAndSkipsProtectedAreas() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let bigVideo = try box.write("Movies/clip.mov", bytes: 40_000)
        let bigModel = try box.write("Downloads/llama.gguf", bytes: 25_000)
        _ = try box.write("Downloads/small.txt", bytes: 1_000)

        // Protected locations must be skipped even when large
        _ = try box.write("Library/Caches/big.bin", bytes: 50_000)
        _ = try box.write("Projects/app/node_modules/big.js", bytes: 50_000)
        _ = try box.write("Apps/Tool.app/Contents/MacOS/Tool", bytes: 50_000)
        _ = try box.write(".hidden/secret.bin", bytes: 50_000)
        _ = try box.write("Downloads/.hiddenfile.bin", bytes: 50_000)

        let settings = LargeFileSettings(minimumBytes: 10_000)
        let scanner = LargeFileScanner(home: box.home, rootsProvider: { [box.home] }, settings: settings)

        var items: [CleanupItem] = []
        for await batch in scanner.scan() { items.append(contentsOf: batch.items) }

        #expect(items.map { $0.url.resolvingSymlinksInPath().path }
                == [bigVideo, bigModel].map { $0.resolvingSymlinksInPath().path })
        #expect(items[0].locationName == LargeFileKind.video.displayName)
        #expect(items[1].locationName == LargeFileKind.aiModel.displayName)

        let validator = LargeFileGuard(rootsProvider: { [box.home] })
        for item in items {
            _ = try validator.validate(item)
        }
    }

    @Test func guardRejectsDirectoriesSymlinksHiddenLibraryPackagesAndNodeModules() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let okFile = try box.write("Downloads/archive.zip", bytes: 20_000)
        let folder = try box.makeDirectory("Downloads/SomeFolder")
        let hiddenFile = try box.write("Downloads/.secret", bytes: 20_000)
        let hiddenDirFile = try box.write(".config/data.bin", bytes: 20_000)
        let libraryFile = try box.write("Library/Application Support/big.db", bytes: 20_000)
        let nodeModulesFile = try box.write("Projects/web/node_modules/big.js", bytes: 20_000)
        let packageFile = try box.write("Apps/Demo.app/Contents/big.bin", bytes: 20_000)
        let symlink = box.home.appendingPathComponent("Downloads/link.zip")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: okFile)

        let validator = LargeFileGuard(rootsProvider: { [box.home] })

        func item(_ url: URL, id: String = LargeFileScanner.locationID) -> CleanupItem {
            TestSandbox.item(url, location: id, name: "Archives", category: .largeFiles, bytes: 20_000)
        }

        _ = try validator.validate(item(okFile))

        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(folder)) }
        #expect(throws: SafetyViolation.isSymbolicLink) { try validator.validate(item(symlink)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(hiddenFile)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(hiddenDirFile)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(libraryFile)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(nodeModulesFile)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(packageFile)) }
        #expect(throws: SafetyViolation.locationNotAllowed) { try validator.validate(item(okFile, id: "other")) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try validator.validate(item(URL(fileURLWithPath: "/etc/hosts")))
        }
    }

    @Test func cleanupEngineTrashesValidatedLargeFile() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let file = try box.write("Downloads/installer.dmg", bytes: 20_000)
        let item = TestSandbox.item(file, location: LargeFileScanner.locationID,
                                    name: "Disk Images", category: .largeFiles, bytes: 20_000)
        let trasher = FakeTrasher()
        let engine = CleanupEngine(safetyGuard: LargeFileGuard(rootsProvider: { [box.home] }), trasher: trasher)

        let report = await engine.execute(CleanupPlan(items: [item]).confirmed())
        #expect(report.trashedCount == 1)
        #expect(trasher.trashed == [file])
    }
}
