import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

private final class StubPermissionChecker: PermissionChecking, @unchecked Sendable {
    var status: PermissionStatus
    init(_ status: PermissionStatus) { self.status = status }
    var fullDiskAccessSettingsURL: URL { LocalPermissionChecker.settingsURL }
    func fullDiskAccessStatus() -> PermissionStatus { status }
}

private final class StubPreferences: AppPreferencesStoring, @unchecked Sendable {
    var hasCompletedOnboarding: Bool
    var defaultLargeFileMinimumBytes: Int64
    var showMenuBarExtra: Bool = true
    var lowDiskWarningGB: Int = 25
    init(onboarded: Bool = false, minBytes: Int64 = 100_000_000) {
        self.hasCompletedOnboarding = onboarded
        self.defaultLargeFileMinimumBytes = minBytes
    }
    func resetOnboarding() { hasCompletedOnboarding = false }
}

private final class StubRoots: ScanRootsStoring, @unchecked Sendable {
    var items: [URL]
    var failWith: ScanRootError?
    init(_ items: [URL] = []) { self.items = items }
    var isCustomized: Bool { true }
    func roots() -> [URL] { items }
    func add(_ url: URL) throws {
        if let failWith { throw failWith }
        items.append(url)
    }
    func remove(_ url: URL) { items.removeAll { $0 == url } }
}

private actor TrackingHistory: CleanupHistoryStoring {
    var cleared = false
    func save(_ report: CleanupReport) async throws -> CleanupRecord? { nil }
    func records() async throws -> [CleanupRecord] { [] }
    func totalBytesRecovered() async throws -> Int64 { 0 }
    func clear() async throws { cleared = true }
}

@MainActor
@Suite("SettingsViewModel")
struct SettingsViewModelTests {
    @Test func onboardingStateAndPermissionRefreshWork() async {
        let permissions = StubPermissionChecker(.denied)
        let prefs = StubPreferences(onboarded: false, minBytes: 250_000_000)
        let roots = StubRoots([URL(fileURLWithPath: "/Users/test/Projects")])
        let largeSettings = LargeFileSettings()
        let history = TrackingHistory()

        let model = SettingsViewModel(permissions: permissions,
                                      preferences: prefs,
                                      rootsStore: roots,
                                      largeFileSettings: largeSettings,
                                      history: history)

        #expect(model.isOnboardingPresented)
        #expect(model.fullDiskAccessStatus == .denied)
        #expect(largeSettings.minimumBytes == 250_000_000)

        permissions.status = .granted
        model.refreshStatus()
        #expect(model.fullDiskAccessStatus == .granted)

        model.completeOnboarding()
        #expect(!model.isOnboardingPresented)
        #expect(prefs.hasCompletedOnboarding)

        model.showOnboarding()
        #expect(model.isOnboardingPresented)

        model.setDefaultLargeFileMinimumBytes(500_000_000)
        #expect(prefs.defaultLargeFileMinimumBytes == 500_000_000)
        #expect(largeSettings.minimumBytes == 500_000_000)

        await model.clearHistory()
        #expect(await history.cleared)
        #expect(model.historyClearedMessage != nil)
    }

    @Test func rootValidationErrorIsSurfacedInSettings() {
        let roots = StubRoots()
        roots.failWith = .tooBroad
        let model = SettingsViewModel(permissions: StubPermissionChecker(.unknown),
                                      preferences: StubPreferences(onboarded: true),
                                      rootsStore: roots,
                                      largeFileSettings: LargeFileSettings(),
                                      history: TrackingHistory())
        #expect(!model.isOnboardingPresented)
        model.addRoot(URL(fileURLWithPath: "/"))
        #expect(model.rootError != nil)
    }
}
