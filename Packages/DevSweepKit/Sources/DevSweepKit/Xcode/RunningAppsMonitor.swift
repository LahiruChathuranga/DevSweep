import Foundation
import AppKit

/// A running developer application that may hold open handles to caches or build folders.
public struct RunningDevApp: Sendable, Equatable, Hashable, Identifiable {
    public let bundleIdentifier: String
    public let displayName: String
    public let affectedHint: String
    public var id: String { bundleIdentifier }

    public init(bundleIdentifier: String, displayName: String, affectedHint: String) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.affectedHint = affectedHint
    }
}

public protocol RunningAppsMonitoring: Sendable {
    func runningApps() -> [RunningDevApp]
}

/// Catalog of developer apps whose caches/build outputs DevSweep can clean, plus live matching rules.
public enum DevAppCatalog {
    public static let xcode = RunningDevApp(
        bundleIdentifier: "com.apple.dt.Xcode",
        displayName: "Xcode",
        affectedHint: "DerivedData and SwiftPM caches"
    )
    public static let simulator = RunningDevApp(
        bundleIdentifier: "com.apple.iphonesimulator",
        displayName: "Simulator",
        affectedHint: "Simulator devices and runtimes"
    )
    public static let androidStudio = RunningDevApp(
        bundleIdentifier: "com.google.android.studio",
        displayName: "Android Studio",
        affectedHint: "Gradle caches and Android build folders"
    )
    public static let vsCode = RunningDevApp(
        bundleIdentifier: "com.microsoft.VSCode",
        displayName: "VS Code",
        affectedHint: "open project build folders"
    )
    public static let cursor = RunningDevApp(
        bundleIdentifier: "com.todesktop.230313mzl4w4u92",
        displayName: "Cursor",
        affectedHint: "open project build folders"
    )

    public static let all: [RunningDevApp] = [xcode, simulator, androidStudio, vsCode, cursor]

    /// Returns only the currently running apps that actually overlap with `items`.
    public static func relevantApps(running: [RunningDevApp], for items: [CleanupItem]) -> [RunningDevApp] {
        guard !items.isEmpty else { return [] }
        let locationIDs = Set(items.map(\.locationID))
        let hasProjectArtifact = items.contains(where: \.isProjectArtifact)
        let hasGradle = locationIDs.contains("mobile.gradle")
            || locationIDs.contains("project.gradle.build")
            || locationIDs.contains("project.gradle.cache")
        let hasXcodeBuild = locationIDs.contains("xcode.derivedData")
            || locationIDs.contains("xcode.spm")
            || locationIDs.contains("project.swiftpm.build")
        let hasSimulators = items.contains { $0.category == .simulators }

        return running.filter { app in
            switch app.bundleIdentifier {
            case xcode.bundleIdentifier:
                return hasXcodeBuild
            case simulator.bundleIdentifier:
                return hasSimulators
            case androidStudio.bundleIdentifier:
                return hasGradle
            case vsCode.bundleIdentifier, cursor.bundleIdentifier:
                return hasProjectArtifact
            default:
                return false
            }
        }
    }
}

public struct NSWorkspaceRunningAppsMonitor: RunningAppsMonitoring {
    public init() {}

    public func runningApps() -> [RunningDevApp] {
        let activeIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )
        return DevAppCatalog.all.filter { activeIDs.contains($0.bundleIdentifier) }
    }
}
