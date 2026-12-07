import Foundation
import Darwin

public enum PermissionStatus: String, Sendable, Equatable {
    case granted
    case denied
    case unknown
}

public protocol PermissionChecking: Sendable {
    func fullDiskAccessStatus() -> PermissionStatus
    var fullDiskAccessSettingsURL: URL { get }
}

/// Checks whether the process appears to have macOS Full Disk Access by attempting a read-only open
/// of standard TCC-protected files (without reading their contents).
public struct LocalPermissionChecker: PermissionChecking {
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    private let probePaths: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                probePaths: [URL]? = nil) {
        self.probePaths = probePaths ?? [
            home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db"),
            home.appendingPathComponent("Library/Safari/Bookmarks.plist"),
            URL(fileURLWithPath: "/Library/Application Support/com.apple.TCC/TCC.db")
        ]
    }

    public var fullDiskAccessSettingsURL: URL { Self.settingsURL }

    public func fullDiskAccessStatus() -> PermissionStatus {
        var sawDenied = false
        for url in probePaths {
            let fd = open(url.path, O_RDONLY)
            if fd >= 0 {
                close(fd)
                return .granted
            }
            if errno == EPERM || errno == EACCES {
                sawDenied = true
            }
        }
        return sawDenied ? .denied : .unknown
    }
}
