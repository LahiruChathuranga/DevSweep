import Foundation
import AppKit

/// Tells whether Xcode is running. Cleaning DerivedData under a running Xcode can break builds.
public protocol XcodeProcessMonitoring: Sendable {
    var isXcodeRunning: Bool { get }
}

public struct NSWorkspaceXcodeMonitor: XcodeProcessMonitoring {
    public static let bundleIdentifier = "com.apple.dt.Xcode"
    public init() {}

    public var isXcodeRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleIdentifier }
    }
}

/// Confirmation-sheet warnings for what is selected. Pure function, easy to test.
public enum CleanupWarnings {
    public static func warnings(for items: [CleanupItem], xcodeRunning: Bool) -> [String] {
        let ids = Set(items.map(\.locationID))
        var result: [String] = []
        if ids.contains("xcode.derivedData"), xcodeRunning {
            result.append("Xcode is running. Quit Xcode first, or open projects may fail to build until they are rebuilt.")
        }
        if ids.contains("xcode.archives") {
            result.append("Archives may be needed to symbolicate crash reports for released builds. Keep any you shipped.")
        }
        if ids.contains("xcode.deviceSupport") || ids.contains("xcode.watchDeviceSupport") {
            result.append("Device Support symbols are downloaded again the next time you debug on that device, which can take a while.")
        }
        return result
    }
}
