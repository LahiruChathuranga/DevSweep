import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class SettingsViewModel {
    static let lowDiskWarningOptionsGB = [15, 25, 50, 100]

    private(set) var fullDiskAccessStatus: PermissionStatus
    private(set) var roots: [URL] = []
    private(set) var rootError: String?
    private(set) var historyClearedMessage: String?
    var isOnboardingPresented: Bool
    var defaultLargeFileMinimumBytes: Int64
    var showMenuBarExtra: Bool {
        didSet { preferences.showMenuBarExtra = showMenuBarExtra }
    }
    var lowDiskWarningGB: Int {
        didSet {
            preferences.lowDiskWarningGB = lowDiskWarningGB
            onDiskThresholdChanged?()
        }
    }
    var onDiskThresholdChanged: (@MainActor () -> Void)?

    private let permissions: any PermissionChecking
    private var preferences: any AppPreferencesStoring
    private let rootsStore: any ScanRootsStoring
    private let largeFileSettings: LargeFileSettings
    private let history: any CleanupHistoryStoring

    init(permissions: any PermissionChecking,
         preferences: any AppPreferencesStoring,
         rootsStore: any ScanRootsStoring,
         largeFileSettings: LargeFileSettings,
         history: any CleanupHistoryStoring) {
        self.permissions = permissions
        self.preferences = preferences
        self.rootsStore = rootsStore
        self.largeFileSettings = largeFileSettings
        self.history = history
        self.fullDiskAccessStatus = permissions.fullDiskAccessStatus()
        self.roots = rootsStore.roots()
        self.defaultLargeFileMinimumBytes = preferences.defaultLargeFileMinimumBytes
        self.largeFileSettings.minimumBytes = preferences.defaultLargeFileMinimumBytes
        self.showMenuBarExtra = preferences.showMenuBarExtra
        self.lowDiskWarningGB = preferences.lowDiskWarningGB
        self.isOnboardingPresented = !preferences.hasCompletedOnboarding
    }

    var fullDiskAccessSettingsURL: URL { permissions.fullDiskAccessSettingsURL }

    func refreshStatus() {
        fullDiskAccessStatus = permissions.fullDiskAccessStatus()
        roots = rootsStore.roots()
    }

    func setDefaultLargeFileMinimumBytes(_ bytes: Int64) {
        defaultLargeFileMinimumBytes = bytes
        preferences.defaultLargeFileMinimumBytes = bytes
        largeFileSettings.minimumBytes = bytes
    }

    func addRoot(_ url: URL) {
        rootError = nil
        do {
            try rootsStore.add(url)
            roots = rootsStore.roots()
        } catch let error as ScanRootError {
            rootError = DevToolsViewModel.message(for: error)
        } catch {
            rootError = "That folder could not be added."
        }
    }

    func removeRoot(_ url: URL) {
        rootError = nil
        rootsStore.remove(url)
        roots = rootsStore.roots()
    }

    func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
        isOnboardingPresented = false
    }

    func showOnboarding() {
        isOnboardingPresented = true
    }

    func clearHistory() async {
        historyClearedMessage = nil
        do {
            try await history.clear()
            historyClearedMessage = "Cleanup history cleared."
        } catch {
            historyClearedMessage = "Could not clear cleanup history."
        }
    }
}
