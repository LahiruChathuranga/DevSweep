import Foundation
import Testing
@testable import DevSweepKit

@Suite("ScanRoots")
struct ScanRootsTests {
    @Test func validatorAcceptsSubfoldersOfHomeAndRejectsBroadOrSystemPaths() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let projects = try box.makeDirectory("Projects")
        let library = try box.makeDirectory("Library/Caches")
        let file = try box.write("Projects/readme.txt")

        let validated = try ScanRootValidator.validate(projects, home: box.home)
        #expect(validated.path == projects.path)

        #expect(throws: ScanRootError.tooBroad) {
            try ScanRootValidator.validate(URL(fileURLWithPath: "/"), home: box.home)
        }
        #expect(throws: ScanRootError.tooBroad) {
            try ScanRootValidator.validate(box.home, home: box.home)
        }
        #expect(throws: ScanRootError.insideLibrary) {
            try ScanRootValidator.validate(library, home: box.home)
        }
        #expect(throws: ScanRootError.notADirectory) {
            try ScanRootValidator.validate(file, home: box.home)
        }
        #expect(throws: ScanRootError.outsideAllowedLocations) {
            try ScanRootValidator.validate(URL(fileURLWithPath: "/usr"), home: box.home)
        }
    }

    @Test func userDefaultsStoreDefaultsAddsRemovesAndRevalidates() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let dev = try box.makeDirectory("Developer")
        let custom = try box.makeDirectory("Workspace")
        let suiteName = "devsweep.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsScanRootsStore(defaults: defaults, home: box.home)
        #expect(!store.isCustomized)
        #expect(store.roots().map(\.path) == [dev.path])

        try store.add(custom)
        #expect(store.isCustomized)
        #expect(store.roots().map(\.path) == [dev.path, custom.path])

        // Adding a duplicate is a no-op
        try store.add(custom)
        #expect(store.roots().count == 2)

        // Removing a folder on disk drops it on next read
        try FileManager.default.removeItem(at: custom)
        #expect(store.roots().map(\.path) == [dev.path])

        store.remove(dev)
        #expect(store.roots().isEmpty)
    }
}

@Suite("ProjectArtifactScanner and Guard")
struct ProjectArtifactTests {
    @Test func scannerFindsMarkedArtifactsAndSkipsUnmarkedOrExcludedFolders() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let root = try box.makeDirectory("Projects")

        // Valid Node project with nested node_modules (nested must NOT be returned separately)
        try box.write("Projects/web/package.json", bytes: 50)
        let webModules = try box.write("Projects/web/node_modules/pkg/index.js", bytes: 4_000)
            .deletingLastPathComponent().deletingLastPathComponent()
        try box.write("Projects/web/node_modules/pkg/package.json", bytes: 50)
        try box.write("Projects/web/node_modules/pkg/node_modules/inner/a.js", bytes: 2_000)

        // Unmarked node_modules (no package.json) must be ignored
        try box.write("Projects/notes/node_modules/fake.js", bytes: 4_000)

        // Valid Python .venv (inside marker pyvenv.cfg) and invalid .venv
        try box.write("Projects/ml/.venv/pyvenv.cfg", bytes: 40)
        let mlVenv = try box.write("Projects/ml/.venv/lib/site.py", bytes: 3_000)
            .deletingLastPathComponent().deletingLastPathComponent()
        try box.write("Projects/ml2/.venv/lib/site.py", bytes: 3_000)

        // Valid SwiftPM .build and Flutter .dart_tool
        try box.write("Projects/cli/Package.swift", bytes: 40)
        let swiftBuild = try box.write("Projects/cli/.build/debug/cli", bytes: 5_000)
            .deletingLastPathComponent().deletingLastPathComponent()
        try box.write("Projects/app/pubspec.yaml", bytes: 40)
        let dartTool = try box.write("Projects/app/.dart_tool/package_config.json", bytes: 2_000)
            .deletingLastPathComponent()

        // Inside .app bundle must be skipped
        try box.write("Projects/MyApp.app/Contents/package.json", bytes: 40)
        try box.write("Projects/MyApp.app/Contents/node_modules/a.js", bytes: 3_000)

        let scanner = ProjectArtifactScanner(rootsProvider: { [root] })
        var items: [CleanupItem] = []
        for await batch in scanner.scan() { items.append(contentsOf: batch.items) }

        let paths = Set(items.map { $0.url.resolvingSymlinksInPath().path })
        #expect(paths == Set([webModules, mlVenv, swiftBuild, dartTool].map { $0.resolvingSymlinksInPath().path }))

        // Every scanned item must pass ProjectArtifactGuard
        let guardValidator = ProjectArtifactGuard(home: box.home, rootsProvider: { [root] })
        for item in items {
            let validated = try guardValidator.validate(item)
            #expect(validated.item == item)
            #expect(item.isProjectArtifact)
            #expect(item.title != item.displayName)
        }
    }

    @Test func guardRejectsMissingMarkerSymlinkOutsideRootAndForbiddenAncestors() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let root = try box.makeDirectory("Projects")
        let other = try box.makeDirectory("Other")

        // Valid node_modules
        try box.write("Projects/app/package.json", bytes: 30)
        let validModules = try box.makeDirectory("Projects/app/node_modules")

        // Missing marker
        let noMarker = try box.makeDirectory("Projects/bare/node_modules")

        // Outside configured roots
        try box.write("Other/app/package.json", bytes: 30)
        let outsideRoot = try box.makeDirectory("Other/app/node_modules")

        // Symlink posing as node_modules
        try box.write("Projects/sym/package.json", bytes: 30)
        let symModules = box.home.appendingPathComponent("Projects/sym/node_modules")
        try FileManager.default.createSymbolicLink(at: symModules, withDestinationURL: other)

        // Nested inside node_modules
        try box.write("Projects/app/node_modules/sub/package.json", bytes: 30)
        let nested = try box.makeDirectory("Projects/app/node_modules/sub/node_modules")

        let validator = ProjectArtifactGuard(home: box.home, rootsProvider: { [root] })

        func item(_ url: URL, id: String = "project.node_modules") -> CleanupItem {
            TestSandbox.item(url, location: id, name: "node_modules", category: .node)
        }

        _ = try validator.validate(item(validModules))

        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(noMarker)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(outsideRoot)) }
        #expect(throws: SafetyViolation.isSymbolicLink) { try validator.validate(item(symModules)) }
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try validator.validate(item(nested)) }
        #expect(throws: SafetyViolation.locationNotAllowed) { try validator.validate(item(validModules, id: "unknown")) }

        let traversal = box.home.appendingPathComponent("Projects/app/../app/node_modules")
        #expect(throws: SafetyViolation.pathTraversal) { try validator.validate(item(traversal)) }
    }

    @Test func compositeValidatorAndEngineMergeSources() async throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let root = try box.makeDirectory("Projects")
        try box.write("Projects/web/package.json", bytes: 20)
        let modules = try box.write("Projects/web/node_modules/a.js", bytes: 4_000)
            .deletingLastPathComponent()
        let npmCache = try box.write(".npm/cache.tgz", bytes: 4_000).deletingLastPathComponent()

        let fixedLocations = DevLocationCatalog.all.filter { $0.id == "node.npm" }
        let fixedEngine = SmartScanService(homeDirectory: box.home, locations: fixedLocations)
        let projectEngine = ProjectArtifactScanner(rootsProvider: { [root] })
        let compositeEngine = CompositeScanEngine([fixedEngine, projectEngine])

        #expect(compositeEngine.scannableCount == fixedEngine.scannableCount + projectEngine.scannableCount)

        var scanned: [CleanupItem] = []
        for await batch in compositeEngine.scan() { scanned.append(contentsOf: batch.items) }
        #expect(Set(scanned.map { $0.url.resolvingSymlinksInPath().path })
                == Set([npmCache, modules].map { $0.resolvingSymlinksInPath().path }))

        let validator = CompositeValidator([
            SafetyGuard(homeDirectory: box.home, locations: fixedLocations),
            ProjectArtifactGuard(home: box.home, rootsProvider: { [root] })
        ])
        let trasher = FakeTrasher()
        let engine = CleanupEngine(safetyGuard: validator, trasher: trasher)
        let report = await engine.execute(CleanupPlan(items: scanned).confirmed())

        #expect(report.trashedCount == 2)
        #expect(report.rejectedCount == 0)
        #expect(Set(trasher.trashed.map { $0.resolvingSymlinksInPath().path })
                == Set([npmCache, modules].map { $0.resolvingSymlinksInPath().path }))
    }
}
