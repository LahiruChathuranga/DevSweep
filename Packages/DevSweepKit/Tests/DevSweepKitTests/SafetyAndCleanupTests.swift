import Testing
import Foundation
@testable import DevSweepKit

@Suite("SafetyGuard")
struct SafetyGuardTests {
    private func makeGuard(_ box: TestSandbox) -> SafetyGuard { SafetyGuard(homeDirectory: box.home) }

    @Test func allowsDirectChildOfChildrenLocation() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let project = try box.write("Library/Developer/Xcode/DerivedData/ProjA/x.o").deletingLastPathComponent()
        let validated = try makeGuard(box).validate(TestSandbox.item(project))
        #expect(validated.resolvedURL.path == project.path)
    }

    @Test func allowsWholeLocationItemForWholeMode() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let npm = try box.write(".npm/_cacache/a").deletingLastPathComponent().deletingLastPathComponent()
        let item = TestSandbox.item(npm, location: "node.npm", name: "npm Cache", category: .node)
        _ = try makeGuard(box).validate(item)
    }

    @Test func rejectsChildOfWholeModeLocation() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let inner = try box.write(".npm/_cacache/a").deletingLastPathComponent()
        let item = TestSandbox.item(inner, location: "node.npm", name: "npm Cache", category: .node)
        #expect(throws: SafetyViolation.outsideAllowedRoot) { try makeGuard(box).validate(item) }
    }

    @Test func rejectsRootItselfForChildrenMode() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let root = try box.makeDirectory("Library/Developer/Xcode/DerivedData")
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try makeGuard(box).validate(TestSandbox.item(root))
        }
    }

    @Test func rejectsGrandchildForChildrenMode() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let deep = try box.write("Library/Developer/Xcode/DerivedData/ProjA/Build/x.o")
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try makeGuard(box).validate(TestSandbox.item(deep))
        }
    }

    @Test func rejectsUnknownLocation() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let file = try box.write("Documents/Project/main.swift")
        #expect(throws: SafetyViolation.locationNotAllowed) {
            try makeGuard(box).validate(TestSandbox.item(file, location: "does.not.exist"))
        }
    }

    @Test func rejectsReviewRequiredLocations() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let archive = try box.write("Library/Developer/Xcode/Archives/App.xcarchive/Info.plist")
            .deletingLastPathComponent()
        #expect(throws: SafetyViolation.locationNotAllowed) {
            try makeGuard(box).validate(TestSandbox.item(archive, location: "xcode.archives", name: "Archives"))
        }
    }

    @Test func rejectsPathOutsideAllowedRoot() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let source = try box.write("Projects/MyApp/Sources/main.swift")
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try makeGuard(box).validate(TestSandbox.item(source))
        }
    }

    @Test func rejectsDotDotTraversal() throws {
        let box = try TestSandbox(); defer { box.remove() }
        try box.makeDirectory("Library/Developer/Xcode/DerivedData/ProjA")
        try box.makeDirectory("Projects/Secret")
        let sneaky = box.home.appendingPathComponent(
            "Library/Developer/Xcode/DerivedData/ProjA/../../../../../../Projects/Secret")
        #expect(throws: SafetyViolation.pathTraversal) {
            try makeGuard(box).validate(TestSandbox.item(sneaky))
        }
    }

    @Test func rejectsMissingItem() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let ghost = box.home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Ghost")
        #expect(throws: SafetyViolation.notFound) { try makeGuard(box).validate(TestSandbox.item(ghost)) }
    }

    @Test func rejectsSymbolicLinkItem() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let target = try box.makeDirectory("Projects/Important")
        try box.makeDirectory("Library/Developer/Xcode/DerivedData")
        let link = box.home.appendingPathComponent("Library/Developer/Xcode/DerivedData/Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(throws: SafetyViolation.isSymbolicLink) {
            try makeGuard(box).validate(TestSandbox.item(link))
        }
    }

    @Test func rejectsRootThatIsASymlinkLeadingOutside() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let outside = try box.makeDirectory("Elsewhere/dd")
        try box.makeDirectory("Elsewhere/dd/ProjA")
        try box.makeDirectory("Library/Developer/Xcode")
        try FileManager.default.createSymbolicLink(
            at: box.home.appendingPathComponent("Library/Developer/Xcode/DerivedData"),
            withDestinationURL: outside)
        let viaLink = box.home.appendingPathComponent("Library/Developer/Xcode/DerivedData/ProjA")
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try makeGuard(box).validate(TestSandbox.item(viaLink))
        }
    }

    @Test func acceptsUnresolvedHomeSpelling() throws {
        // /var/... vs /private/var/... must not cause false rejections.
        let box = try TestSandbox(); defer { box.remove() }
        let project = try box.write("Library/Developer/Xcode/DerivedData/ProjA/x").deletingLastPathComponent()
        let unresolved = URL(fileURLWithPath: project.path.replacingOccurrences(of: "/private/var", with: "/var"))
        _ = try makeGuard(box).validate(TestSandbox.item(unresolved))
    }

    @Test func catalogOnlyAllowsRegenerableLocations() throws {
        let box = try TestSandbox(); defer { box.remove() }
        for location in DevLocationCatalog.all where location.reclaimClass == .reviewRequired {
            let url = try box.makeDirectory(location.relativePath)
            let item = TestSandbox.item(url, location: location.id, name: location.name, category: location.category)
            #expect(throws: SafetyViolation.locationNotAllowed) { try makeGuard(box).validate(item) }
        }
    }
}

@Suite("CleanupEngine")
struct CleanupEngineTests {
    private func engine(_ box: TestSandbox, trasher: any Trashing) -> CleanupEngine {
        CleanupEngine(safetyGuard: SafetyGuard(homeDirectory: box.home), trasher: trasher,
                      now: { Date(timeIntervalSince1970: 1_000) })
    }

    @Test func trashesConfirmedValidItems() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let a = try box.write("Library/Developer/Xcode/DerivedData/A/f").deletingLastPathComponent()
        let b = try box.write("Library/Developer/Xcode/DerivedData/B/f").deletingLastPathComponent()
        let trasher = FakeTrasher()
        let plan = CleanupPlan(items: [TestSandbox.item(a, bytes: 10), TestSandbox.item(b, bytes: 20)]).confirmed()
        let report = await engine(box, trasher: trasher).execute(plan, progress: nil)
        #expect(report.trashedCount == 2)
        #expect(report.bytesRecovered == 30)
        #expect(Set(trasher.trashed.map(\.path)) == [a.path, b.path])
        #expect(report.date == Date(timeIntervalSince1970: 1_000))
    }

    @Test func doesNothingWithoutConfirmation() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let a = try box.write("Library/Developer/Xcode/DerivedData/A/f").deletingLastPathComponent()
        let trasher = FakeTrasher()
        let report = await engine(box, trasher: trasher)
            .execute(CleanupPlan(items: [TestSandbox.item(a)]), progress: nil)
        #expect(trasher.trashed.isEmpty)
        #expect(report.results.first?.outcome == .rejected(.notConfirmed))
    }

    @Test func ignoresItemsAddedAfterConfirmation() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let a = try box.write("Library/Developer/Xcode/DerivedData/A/f").deletingLastPathComponent()
        let b = try box.write("Library/Developer/Xcode/DerivedData/B/f").deletingLastPathComponent()
        let confirmed = CleanupPlan(items: [TestSandbox.item(a)]).confirmed()
        let tampered = CleanupPlan(items: confirmed.items + [TestSandbox.item(b)],
                                   confirmation: confirmed.confirmation)
        let trasher = FakeTrasher()
        let report = await engine(box, trasher: trasher).execute(tampered, progress: nil)
        #expect(trasher.trashed.map(\.path) == [a.path])
        #expect(report.rejectedCount == 1)
    }

    @Test func safetyGuardRunsBeforeEveryRemoval() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let source = try box.write("Projects/App/main.swift")
        let trasher = FakeTrasher()
        let plan = CleanupPlan(items: [TestSandbox.item(source)]).confirmed()
        let report = await engine(box, trasher: trasher).execute(plan, progress: nil)
        #expect(trasher.trashed.isEmpty)
        #expect(box.exists(source))
        #expect(report.results.first?.outcome == .rejected(.outsideAllowedRoot))
    }

    @Test func recordsFailuresAndContinues() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let a = try box.write("Library/Developer/Xcode/DerivedData/A/f").deletingLastPathComponent()
        let b = try box.write("Library/Developer/Xcode/DerivedData/B/f").deletingLastPathComponent()
        let trasher = FakeTrasher(failingPaths: [a.path])
        let plan = CleanupPlan(items: [TestSandbox.item(a, bytes: 5), TestSandbox.item(b, bytes: 7)]).confirmed()
        let report = await engine(box, trasher: trasher).execute(plan, progress: nil)
        #expect(report.failedCount == 1)
        #expect(report.trashedCount == 1)
        #expect(report.bytesRecovered == 7)
        #expect(report.results[0].outcome == .failed("boom"))
    }

    @Test func reportsProgress() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let a = try box.write("Library/Developer/Xcode/DerivedData/A/f").deletingLastPathComponent()
        let b = try box.write("Library/Developer/Xcode/DerivedData/B/f").deletingLastPathComponent()
        let progress = ProgressBox()
        let plan = CleanupPlan(items: [TestSandbox.item(a), TestSandbox.item(b)]).confirmed()
        _ = await engine(box, trasher: FakeTrasher()).execute(plan) { progress.add($0, $1) }
        #expect(progress.values == [[1, 2], [2, 2]])
    }

    @Test func emptyPlanProducesEmptyReport() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let report = await engine(box, trasher: FakeTrasher()).execute(CleanupPlan(items: []).confirmed(), progress: nil)
        #expect(report.results.isEmpty)
        #expect(report.bytesRecovered == 0)
    }

    @Test func fileManagerTrasherMovesToTrashAndIsRecoverable() throws {
        let box = try TestSandbox(); defer { box.remove() }
        let file = try box.write("victim.txt")
        let trashed = try FileManagerTrasher().moveToTrash(file)
        #expect(!box.exists(file))
        let location = try #require(trashed)
        #expect(FileManager.default.fileExists(atPath: location.path))
        try? FileManager.default.removeItem(at: location)
    }

    @Test func endToEndWithRealTrashLeavesOtherFilesUntouched() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let project = try box.write("Library/Developer/Xcode/DerivedData/ProjA/x.o").deletingLastPathComponent()
        let sibling = try box.write("Library/Developer/Xcode/DerivedData/ProjB/y.o")
        let source = try box.write("Projects/App/main.swift")
        let engine = CleanupEngine(safetyGuard: SafetyGuard(homeDirectory: box.home))
        let report = await engine.execute(CleanupPlan(items: [TestSandbox.item(project)]).confirmed(), progress: nil)
        #expect(report.trashedCount == 1)
        #expect(!box.exists(project))
        #expect(box.exists(sibling))
        #expect(box.exists(source))
        // Tidy: remove from the Trash.
        let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash/ProjA")
        try? FileManager.default.removeItem(at: trash)
    }
}
