import Foundation

public enum ScanRootError: Error, Equatable {
    case notADirectory
    /// "/", the home folder itself, or a system location.
    case tooBroad
    case insideLibrary
    case outsideAllowedLocations
}

public enum ScanRootValidator {
    /// Roots must be real folders inside the home folder (not Library, not the home folder itself),
    /// or a folder on an external volume.
    public static func validate(_ url: URL, home: URL) throws -> URL {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), isDir.boolValue else {
            throw ScanRootError.notADirectory
        }
        let homeParts = home.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let parts = resolved.pathComponents
        if parts.count <= 1 { throw ScanRootError.tooBroad }
        if parts.starts(with: homeParts) {
            if parts.count == homeParts.count { throw ScanRootError.tooBroad }
            if parts[homeParts.count].lowercased() == "library" { throw ScanRootError.insideLibrary }
            return resolved
        }
        if parts.starts(with: ["/", "Volumes"]) {
            if parts.count <= 3 { throw ScanRootError.tooBroad }
            return resolved
        }
        throw ScanRootError.outsideAllowedLocations
    }

    public static func isAllowed(_ url: URL, home: URL) -> Bool { (try? validate(url, home: home)) != nil }
}

public enum DefaultScanRoots {
    static let names = ["Developer", "Projects", "Code", "dev", "Sites", "Documents"]

    /// Common project folders that exist on this Mac.
    public static func existing(home: URL) -> [URL] {
        names.map { home.appendingPathComponent($0) }.filter { ScanRootValidator.isAllowed($0, home: home) }
    }
}

public protocol ScanRootsStoring: Sendable {
    /// Current roots (explicit list if the user customised it, else existing common folders).
    func roots() -> [URL]
    func add(_ url: URL) throws
    func remove(_ url: URL)
    var isCustomized: Bool { get }
}

public final class UserDefaultsScanRootsStore: ScanRootsStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let home: URL
    private let key: String

    public init(defaults: UserDefaults = .standard,
                home: URL = FileManager.default.homeDirectoryForCurrentUser,
                key: String = "devsweep.projectRoots") {
        self.defaults = defaults
        self.home = home
        self.key = key
    }

    public var isCustomized: Bool { defaults.object(forKey: key) != nil }

    public func roots() -> [URL] {
        if let stored = defaults.stringArray(forKey: key) {
            // Re-validate on every read: folders may have been removed or moved since.
            return stored.map { URL(fileURLWithPath: $0) }.filter { ScanRootValidator.isAllowed($0, home: home) }
        }
        return DefaultScanRoots.existing(home: home)
    }

    public func add(_ url: URL) throws {
        let validated = try ScanRootValidator.validate(url, home: home)
        var paths = roots().map(\.path)
        guard !paths.contains(validated.path) else { return }
        paths.append(validated.path)
        defaults.set(paths, forKey: key)
    }

    public func remove(_ url: URL) {
        let target = url.resolvingSymlinksInPath().standardizedFileURL.path
        let paths = roots().map(\.path).filter { $0 != target }
        defaults.set(paths, forKey: key)
    }
}
