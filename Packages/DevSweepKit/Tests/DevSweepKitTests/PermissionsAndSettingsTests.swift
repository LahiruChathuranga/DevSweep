import Foundation
import Testing
@testable import DevSweepKit

@Suite("Permissions and AppPreferences")
struct PermissionsAndSettingsTests {
    @Test func permissionCheckerReportsGrantedDeniedAndUnknown() throws {
        let box = try TestSandbox()
        defer { box.remove() }

        let readable = try box.write("probe.db", bytes: 10)
        let missing = box.home.appendingPathComponent("does-not-exist.db")
        let unreadable = try box.write("locked.db", bytes: 10)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: unreadable.path) }

        #expect(LocalPermissionChecker(probePaths: [readable]).fullDiskAccessStatus() == .granted)
        #expect(LocalPermissionChecker(probePaths: [missing]).fullDiskAccessStatus() == .unknown)
        #expect(LocalPermissionChecker(probePaths: [unreadable]).fullDiskAccessStatus() == .denied)
        #expect(LocalPermissionChecker(probePaths: [unreadable, readable]).fullDiskAccessStatus() == .granted)
        #expect(LocalPermissionChecker().fullDiskAccessSettingsURL.scheme == "x-apple.systempreferences")
    }

    @Test func appPreferencesPersistsOnboardingAndLargeFileThreshold() {
        let suiteName = "devsweep.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsAppPreferencesStore(defaults: defaults)
        #expect(!store.hasCompletedOnboarding)
        #expect(store.defaultLargeFileMinimumBytes == UserDefaultsAppPreferencesStore.defaultLargeFileMinimum)

        store.hasCompletedOnboarding = true
        store.defaultLargeFileMinimumBytes = 500_000_000
        #expect(store.hasCompletedOnboarding)
        #expect(store.defaultLargeFileMinimumBytes == 500_000_000)

        store.resetOnboarding()
        #expect(!store.hasCompletedOnboarding)
    }
}
