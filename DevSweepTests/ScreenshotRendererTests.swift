import Testing
import SwiftUI
import AppKit
import DevSweepKit
@testable import DevSweep

private struct DemoAnalytics: StorageAnalyzing {
    var locationCount: Int { 11 }

    func volumeInfo() throws -> VolumeInfo {
        VolumeInfo(name: "Macintosh HD", totalBytes: 512_000_000_000, availableBytes: 100_000_000_000)
    }

    func scanDevelopmentLocations() -> AsyncStream<LocationUsage> {
        let map: [String: Int64] = [
            "xcode.derivedData": 34_200_000_000,
            "xcode.archives": 18_000_000_000,
            "xcode.deviceSupport": 4_000_000_000,
            "sim.coreSimulator": 57_800_000_000,
            "node.npm": 3_200_000_000,
            "node.yarn": 1_800_000_000,
            "mobile.gradle": 6_100_000_000,
            "mobile.cocoapods": 3_400_000_000,
            "mobile.pubCache": 2_300_000_000,
            "python.pip": 1_600_000_000,
            "ai.ollama": 4_800_000_000
        ]
        return AsyncStream { continuation in
            for loc in DevLocationCatalog.all {
                if let bytes = map[loc.id] {
                    continuation.yield(LocationUsage(location: loc, bytes: bytes, fileCount: 120, hadAccessErrors: false))
                }
            }
            continuation.finish()
        }
    }
}

private struct EmptyScan: ScanEngine {
    var scannableCount: Int { 0 }
    func scan() -> AsyncStream<ScanBatch> { AsyncStream { $0.finish() } }
}

private struct EmptyCleanup: CleanupExecuting {
    func execute(_ plan: CleanupPlan, progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
}

private actor DemoHistory: CleanupHistoryStoring {
    func save(_ report: CleanupReport) async throws -> CleanupRecord? { nil }
    func records() async throws -> [CleanupRecord] { [] }
    func totalBytesRecovered() async throws -> Int64 { 142_800_000_000 }
    func clear() async throws {}
}

private struct DemoSimulators: SimulatorServicing {
    func listDevices() async throws -> [SimulatorDevice] { [] }
    func listRuntimes() async throws -> [SimulatorRuntime] { [] }
    func delete(_ devices: [SimulatorDevice], confirmation: CleanupConfirmation?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
    func deleteRuntimes(_ runtimes: [SimulatorRuntime], confirmation: CleanupConfirmation?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
}

private struct DemoMonitor: XcodeProcessMonitoring { var isXcodeRunning: Bool { false } }
private struct DemoPermissions: PermissionChecking {
    var fullDiskAccessSettingsURL: URL { LocalPermissionChecker.settingsURL }
    func fullDiskAccessStatus() -> PermissionStatus { .granted }
}
private final class DemoPrefs: AppPreferencesStoring, @unchecked Sendable {
    var hasCompletedOnboarding = true
    var defaultLargeFileMinimumBytes: Int64 = 100_000_000
    var showMenuBarExtra = true
    var lowDiskWarningGB = 25
    func resetOnboarding() { hasCompletedOnboarding = false }
}
private final class DemoRoots: ScanRootsStoring, @unchecked Sendable {
    var isCustomized: Bool { true }
    func roots() -> [URL] { [URL(fileURLWithPath: "/Users/dev/Projects"), URL(fileURLWithPath: "/Users/dev/Developer")] }
    func add(_ url: URL) throws {}
    func remove(_ url: URL) {}
}

@MainActor
@Suite("ScreenshotRenderer")
struct ScreenshotRendererTests {
    @Test func renderLightAndDarkScreenshotsWhenRequested() async throws {
        guard let outputDir = ProcessInfo.processInfo.environment["DEVSWEEP_SCREENSHOT_DIR"],
              !outputDir.isEmpty else {
            return
        }

        let env = AppEnvironment(
            storageAnalytics: DemoAnalytics(),
            scanEngine: EmptyScan(),
            cleanupEngine: EmptyCleanup(),
            historyStore: DemoHistory(),
            xcodeScanEngine: EmptyScan(),
            xcodeCleanupEngine: EmptyCleanup(),
            simulatorService: DemoSimulators(),
            xcodeMonitor: DemoMonitor(),
            devToolsScanEngine: EmptyScan(),
            devToolsCleanupEngine: EmptyCleanup(),
            scanRootsStore: DemoRoots(),
            largeFilesScanEngine: EmptyScan(),
            largeFilesCleanupEngine: EmptyCleanup(),
            largeFileSettings: LargeFileSettings(),
            duplicatesScanEngine: EmptyScan(),
            duplicatesCleanupEngine: EmptyCleanup(),
            duplicateSettings: DuplicateSettings(),
            permissionChecker: DemoPermissions(),
            preferencesStore: DemoPrefs()
        )
        env.overview.refresh()
        await env.history.load()
        for _ in 0..<200 where env.overview.isScanning {
            try await Task.sleep(for: .milliseconds(10))
        }

        try FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

        for (name, scheme, appearance) in [
            ("overview-light.png", ColorScheme.light, NSAppearance(named: .aqua)!),
            ("overview-dark.png", ColorScheme.dark, NSAppearance(named: .darkAqua)!)
        ] {
            let root = ZStack(alignment: .topLeading) {
                RootView()
                    .environment(env)
                    .preferredColorScheme(scheme)
                    .environment(\.colorScheme, scheme)
                // Decorative traffic lights for clean standalone screenshot framing
                HStack(spacing: 8) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                    Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 12, height: 12)
                }
                .padding(.leading, 18)
                .padding(.top, 19)
            }
            .frame(width: 1180, height: 820)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.appearance = appearance
            window.isOpaque = false
            window.backgroundColor = .clear
            let hosting = NSHostingView(rootView: root)
            hosting.appearance = appearance
            hosting.frame = NSRect(x: 0, y: 0, width: 1180, height: 820)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))

            let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)!
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(to: URL(fileURLWithPath: "\(outputDir)/\(name)"))
        }
    }
}
