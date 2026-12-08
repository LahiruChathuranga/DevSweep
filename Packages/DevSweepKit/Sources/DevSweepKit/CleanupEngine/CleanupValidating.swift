import Foundation

/// Anything that can approve an item for removal. The engine only removes what a validator approves.
public protocol CleanupValidating: Sendable {
    func validate(_ item: CleanupItem) throws -> ValidatedItem
}

extension SafetyGuard: CleanupValidating {}

/// Approves an item if any member validator approves it. Each member is strict about its own
/// locations, so the union never allows more than the individual guards do.
public struct CompositeValidator: CleanupValidating {
    private let validators: [any CleanupValidating]

    public init(_ validators: [any CleanupValidating]) { self.validators = validators }

    public func validate(_ item: CleanupItem) throws -> ValidatedItem {
        var specific: SafetyViolation?
        for validator in validators {
            do { return try validator.validate(item) }
            catch let violation as SafetyViolation where violation != .locationNotAllowed {
                specific = specific ?? violation
            } catch {}
        }
        // Prefer the reason from the guard that owns the location.
        throw specific ?? SafetyViolation.locationNotAllowed
    }
}

enum PathSafety {
    static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "xcodeproj", "xcworkspace", "photoslibrary", "photolibrary",
        "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "sparsebundle", "logicx", "band",
        "plugin", "kext", "prefpane"
    ]

    /// Rejects non-file URLs, null bytes, and `..` path traversal components.
    static func checkRawURL(_ url: URL) throws {
        guard url.isFileURL, !url.path.contains("\0"), !url.pathComponents.contains("..") else {
            throw SafetyViolation.pathTraversal
        }
    }

    /// lstat-based type of the item itself (does not follow symlinks). nil when missing.
    static func fileType(at url: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    /// Parent chain resolved, final component kept (so a symlink item stays visible as such).
    static func resolvedKeepingLast(_ url: URL) -> URL {
        let standardized = url.standardizedFileURL
        return standardized.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(standardized.lastPathComponent)
    }
}
