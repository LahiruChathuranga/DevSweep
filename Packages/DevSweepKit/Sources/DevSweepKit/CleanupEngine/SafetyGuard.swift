import Foundation

public enum SafetyViolation: Error, Equatable, Sendable {
    /// Unknown location, or one that is not classed as regenerable.
    case locationNotAllowed
    case pathTraversal
    case notFound
    case isSymbolicLink
    /// Resolved path is not exactly where this location's rules allow removal.
    case outsideAllowedRoot
    case notConfirmed
}

public struct ValidatedItem: Sendable, Equatable {
    public let item: CleanupItem
    /// The resolved path that will be moved to the Trash.
    public let resolvedURL: URL
}

/// Central allow-list check. Runs immediately before every removal.
///
/// Rules:
/// - Only locations classed `.regenerable` may be cleaned.
/// - `.whole` locations: the item must be exactly the location folder.
/// - `.children` locations: the item must be a direct child of the location folder.
/// - Symbolic links are never removed, and symlinks in parent folders must not lead outside the root.
public struct SafetyGuard: Sendable {
    private let rules: [String: (root: [String], mode: ItemMode)]

    public init(homeDirectory: URL, locations: [DevLocation] = DevLocationCatalog.all) {
        let home = homeDirectory.resolvingSymlinksInPath()
        var rules: [String: (root: [String], mode: ItemMode)] = [:]
        for location in locations where location.reclaimClass == .regenerable {
            let root = home.appendingPathComponent(location.relativePath).standardizedFileURL
            rules[location.id] = (root.pathComponents, location.itemMode)
        }
        self.rules = rules
    }

    public func validate(_ item: CleanupItem) throws -> ValidatedItem {
        guard let rule = rules[item.locationID] else { throw SafetyViolation.locationNotAllowed }
        guard !item.url.pathComponents.contains("..") else { throw SafetyViolation.pathTraversal }

        // lstat-based: does not follow symlinks, and sees broken links.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: item.url.path) else {
            throw SafetyViolation.notFound
        }
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            throw SafetyViolation.isSymbolicLink
        }

        // Resolve symlinks in the parent chain, keep the final component as is.
        let standardized = item.url.standardizedFileURL
        let resolved = standardized.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(standardized.lastPathComponent)
        let components = resolved.pathComponents

        guard components.starts(with: rule.root) else { throw SafetyViolation.outsideAllowedRoot }
        switch rule.mode {
        case .whole:
            guard components.count == rule.root.count else { throw SafetyViolation.outsideAllowedRoot }
        case .children:
            guard components.count == rule.root.count + 1 else { throw SafetyViolation.outsideAllowedRoot }
        }
        return ValidatedItem(item: item, resolvedURL: resolved)
    }
}
