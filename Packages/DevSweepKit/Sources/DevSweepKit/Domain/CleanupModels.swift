import Foundation

/// A single thing the user can choose to remove.
public struct CleanupItem: Sendable, Identifiable, Equatable, Hashable {
    /// The item's absolute path; unique.
    public var id: String { url.path }
    public let url: URL
    public let locationID: String
    public let locationName: String
    public let category: StorageCategory
    public let bytes: Int64
    public let fileCount: Int
    public let modificationDate: Date?

    public init(url: URL, locationID: String, locationName: String, category: StorageCategory,
                bytes: Int64, fileCount: Int, modificationDate: Date?) {
        self.url = url
        self.locationID = locationID
        self.locationName = locationName
        self.category = category
        self.bytes = bytes
        self.fileCount = fileCount
        self.modificationDate = modificationDate
    }

    public var displayName: String { url.lastPathComponent }

    /// Project artifacts (node_modules, build...) are identified by the project folder.
    public var isProjectArtifact: Bool { locationID.hasPrefix("project.") }

    /// Name to show in lists: the project folder for project artifacts, otherwise the file/folder name.
    public var title: String {
        isProjectArtifact ? url.deletingLastPathComponent().lastPathComponent : displayName
    }
}

/// Explicit user confirmation for a specific set of items.
public struct CleanupConfirmation: Sendable, Equatable {
    public let date: Date
    public let confirmedItemIDs: Set<String>

    public init(date: Date, confirmedItemIDs: Set<String>) {
        self.date = date
        self.confirmedItemIDs = confirmedItemIDs
    }
}

/// A request to remove items. The engine acts only on items covered by the confirmation.
public struct CleanupPlan: Sendable, Equatable {
    public let items: [CleanupItem]
    public let confirmation: CleanupConfirmation?

    public init(items: [CleanupItem], confirmation: CleanupConfirmation? = nil) {
        self.items = items
        self.confirmation = confirmation
    }

    public var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }

    /// Returns a copy carrying the user's confirmation for exactly these items.
    public func confirmed(at date: Date = Date()) -> CleanupPlan {
        CleanupPlan(items: items,
                    confirmation: CleanupConfirmation(date: date,
                                                      confirmedItemIDs: Set(items.map(\.id))))
    }
}

public enum CleanupOutcome: Sendable, Equatable {
    /// Moved to the Trash (recoverable).
    case trashed
    /// Permanently removed (for example simulators, deleted through simctl). Not recoverable.
    case deleted
    case rejected(SafetyViolation)
    case failed(String)
}

public struct CleanupItemResult: Sendable, Equatable {
    public let item: CleanupItem
    public let outcome: CleanupOutcome

    public init(item: CleanupItem, outcome: CleanupOutcome) {
        self.item = item
        self.outcome = outcome
    }
}

public struct CleanupReport: Sendable, Equatable {
    public let date: Date
    public let results: [CleanupItemResult]

    public init(date: Date, results: [CleanupItemResult]) {
        self.date = date
        self.results = results
    }

    public var trashedItems: [CleanupItem] {
        results.filter { $0.outcome == .trashed }.map(\.item)
    }
    public var trashedCount: Int { trashedItems.count }
    public var permanentlyDeletedItems: [CleanupItem] {
        results.filter { $0.outcome == .deleted }.map(\.item)
    }
    /// Everything that is gone from its original place, whether trashed or permanently deleted.
    public var removedItems: [CleanupItem] { trashedItems + permanentlyDeletedItems }
    public var removedCount: Int { removedItems.count }
    /// Based on sizes measured at scan time.
    public var bytesRecovered: Int64 { removedItems.reduce(0) { $0 + $1.bytes } }
    public var rejectedCount: Int {
        results.filter { if case .rejected = $0.outcome { true } else { false } }.count
    }
    public var failedCount: Int {
        results.filter { if case .failed = $0.outcome { true } else { false } }.count
    }
}

/// A persisted history entry.
public struct CleanupRecord: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let date: Date
    public let categoryNames: [String]
    public let itemCount: Int
    public let bytesRecovered: Int64
    public let failedCount: Int
    public let paths: [String]

    public init(id: UUID = UUID(), date: Date, categoryNames: [String], itemCount: Int,
                bytesRecovered: Int64, failedCount: Int, paths: [String]) {
        self.id = id
        self.date = date
        self.categoryNames = categoryNames
        self.itemCount = itemCount
        self.bytesRecovered = bytesRecovered
        self.failedCount = failedCount
        self.paths = paths
    }
}
