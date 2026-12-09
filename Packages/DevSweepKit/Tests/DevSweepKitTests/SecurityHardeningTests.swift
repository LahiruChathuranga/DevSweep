import Foundation
import Testing
@testable import DevSweepKit

@Suite("Security Hardening")
struct SecurityHardeningTests {
    @Test func caseInsensitiveLibraryPathsAreRejectedAcrossGuards() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let lowerLib = try box.makeDirectory("library/Caches")
        let lowerFile = try box.write("library/Caches/secret.db", bytes: 4_000)

        #expect(throws: ScanRootError.insideLibrary) {
            try ScanRootValidator.validate(lowerLib, home: box.home)
        }

        let largeGuard = LargeFileGuard(rootsProvider: { [box.home] })
        let largeItem = TestSandbox.item(lowerFile, location: LargeFileScanner.locationID,
                                         name: "Other", category: .largeFiles, bytes: 4_000)
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try largeGuard.validate(largeItem)
        }

        let dupGuard = DuplicateFileGuard(rootsProvider: { [box.home] })
        let dupItem = TestSandbox.item(lowerFile, location: "duplicate.1234567890",
                                       name: "Duplicate", category: .largeFiles, bytes: 4_000)
        #expect(throws: SafetyViolation.outsideAllowedRoot) {
            try dupGuard.validate(dupItem)
        }
    }

    @Test func safetyGuardRejectsNonFileURLs() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let guardCheck = SafetyGuard(homeDirectory: box.home)
        let webItem = CleanupItem(url: URL(string: "https://example.com/Library/Developer/Xcode/DerivedData/Foo")!,
                                  locationID: "xcode.derivedData", locationName: "DerivedData",
                                  category: .xcode, bytes: 100, fileCount: 1, modificationDate: nil)
        #expect(throws: SafetyViolation.pathTraversal) {
            try guardCheck.validate(webItem)
        }
    }

    @Test func processRunnerTerminatesChildWhenTaskIsCancelled() async {
        let runner = ProcessRunner(timeout: 30)
        let start = Date()
        let task = Task {
            try await runner.run(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"])
        }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("Expected CancellationError")
        } catch is CancellationError {
            #expect(Date().timeIntervalSince(start) < 2.0)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func updateCheckerValidatesSemverAndTrustedReleaseURLs() {
        #expect(UpdateCheckerService.isNewerVersion("0.2.0", than: "0.1.0"))
        #expect(UpdateCheckerService.isNewerVersion("v0.1.1", than: "0.1.0"))
        #expect(UpdateCheckerService.isNewerVersion("1.0.0", than: "0.9.9"))
        #expect(!UpdateCheckerService.isNewerVersion("0.1.0", than: "0.1.0"))
        #expect(!UpdateCheckerService.isNewerVersion("0.0.9", than: "0.1.0"))

        #expect(UpdateCheckerService.isTrustedReleaseURL(
            URL(string: "https://github.com/LahiruChathuranga/DevSweep/releases/tag/v0.2.0")!
        ))
        #expect(!UpdateCheckerService.isTrustedReleaseURL(
            URL(string: "http://github.com/LahiruChathuranga/DevSweep/releases/tag/v0.2.0")!
        ))
        #expect(!UpdateCheckerService.isTrustedReleaseURL(
            URL(string: "https://evil.example.com/LahiruChathuranga/DevSweep/releases/tag/v0.2.0")!
        ))
        #expect(!UpdateCheckerService.isTrustedReleaseURL(
            URL(string: "https://github.com/OtherUser/DevSweep/releases/tag/v0.2.0")!
        ))
    }

    @Test func runningAppsCatalogMatchesOnlyRelevantItems() {
        let allRunning = [DevAppCatalog.xcode, DevAppCatalog.androidStudio, DevAppCatalog.vsCode]

        let derived = TestSandbox.item(URL(fileURLWithPath: "/t/DD/App"), location: "xcode.derivedData",
                                       name: "DerivedData", category: .xcode)
        let gradle = TestSandbox.item(URL(fileURLWithPath: "/t/.gradle/caches"), location: "mobile.gradle",
                                      name: "Gradle Caches", category: .mobile)
        let nodeMods = TestSandbox.item(URL(fileURLWithPath: "/t/web/node_modules"), location: "project.node_modules",
                                        name: "node_modules", category: .node)
        let pip = TestSandbox.item(URL(fileURLWithPath: "/t/pip"), location: "python.pip",
                                   name: "pip Cache", category: .python)

        #expect(DevAppCatalog.relevantApps(running: allRunning, for: [derived]) == [DevAppCatalog.xcode])
        #expect(DevAppCatalog.relevantApps(running: allRunning, for: [gradle]) == [DevAppCatalog.androidStudio])
        #expect(DevAppCatalog.relevantApps(running: allRunning, for: [nodeMods]) == [DevAppCatalog.vsCode])
        #expect(DevAppCatalog.relevantApps(running: allRunning, for: [pip]).isEmpty)
        #expect(DevAppCatalog.relevantApps(running: allRunning, for: []).isEmpty)
    }
}
