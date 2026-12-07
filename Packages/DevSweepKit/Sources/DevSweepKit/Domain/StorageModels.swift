import Foundation

/// High-level grouping used on the dashboard.
public enum StorageCategory: String, CaseIterable, Sendable, Identifiable {
    case xcode
    case simulators
    case node
    case mobile      // Android / Gradle / Flutter / CocoaPods
    case python
    case docker
    case aiModels
    case largeFiles

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .xcode: "Xcode"
        case .simulators: "Simulators"
        case .node: "Node.js"
        case .mobile: "Mobile Toolchains"
        case .python: "Python"
        case .docker: "Docker"
        case .aiModels: "AI Models"
        case .largeFiles: "Large Files"
        }
    }
}

/// How a location relates to cleanup. Deliberately conservative.
public enum ReclaimClass: String, Sendable {
    /// Rebuilt or re-downloaded automatically by tooling. Counts toward "potential cleanup".
    case regenerable
    /// May contain irreplaceable or costly-to-recreate data (archives, simulators,
    /// models, Docker volumes). Shown for review, never counted as safe potential.
    case reviewRequired
}

/// How a location is split into cleanable items.
public enum ItemMode: String, Sendable {
    /// The whole location folder is one item.
    case whole
    /// Each direct child of the location folder is its own item (e.g. per-project DerivedData).
    case children
    /// Items two levels down (e.g. Archives/<date>/<App>.xcarchive).
    case grandchildren
}

/// A well-known, fixed development location relative to the user's home folder.
public struct DevLocation: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let category: StorageCategory
    public let relativePath: String
    public let reclaimClass: ReclaimClass
    public let summary: String
    public let itemMode: ItemMode
    /// When set, only items with this path extension are ever offered or removed.
    public let requiredPathExtension: String?

    public init(id: String, name: String, category: StorageCategory,
                relativePath: String, reclaimClass: ReclaimClass, summary: String,
                itemMode: ItemMode = .whole, requiredPathExtension: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.relativePath = relativePath
        self.reclaimClass = reclaimClass
        self.summary = summary
        self.itemMode = itemMode
        self.requiredPathExtension = requiredPathExtension
    }
}

/// Measured size for one location.
public struct LocationUsage: Sendable, Identifiable, Equatable {
    public var id: String { location.id }
    public let location: DevLocation
    public let bytes: Int64
    public let fileCount: Int
    /// True when some entries could not be read (permissions). Size is a lower bound.
    public let hadAccessErrors: Bool

    public init(location: DevLocation, bytes: Int64, fileCount: Int, hadAccessErrors: Bool) {
        self.location = location
        self.bytes = bytes
        self.fileCount = fileCount
        self.hadAccessErrors = hadAccessErrors
    }
}

public struct VolumeInfo: Sendable, Equatable {
    public let name: String
    public let totalBytes: Int64
    /// Available space including purgeable space, as Finder reports it.
    public let availableBytes: Int64
    public var usedBytes: Int64 { max(0, totalBytes - availableBytes) }

    public init(name: String, totalBytes: Int64, availableBytes: Int64) {
        self.name = name
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
    }
}

public struct CategoryTotal: Sendable, Identifiable, Equatable {
    public var id: StorageCategory { category }
    public let category: StorageCategory
    public let bytes: Int64
}

/// Aggregates measured locations for display.
public struct StorageSummary: Sendable, Equatable {
    public let usages: [LocationUsage]

    public init(usages: [LocationUsage]) { self.usages = usages }

    public var developmentBytes: Int64 { usages.reduce(0) { $0 + $1.bytes } }

    public var potentialCleanupBytes: Int64 {
        usages.filter { $0.location.reclaimClass == .regenerable }.reduce(0) { $0 + $1.bytes }
    }

    public var reviewRequiredBytes: Int64 {
        usages.filter { $0.location.reclaimClass == .reviewRequired }.reduce(0) { $0 + $1.bytes }
    }

    public var hasAccessErrors: Bool { usages.contains { $0.hadAccessErrors } }

    public var categoryTotals: [CategoryTotal] {
        var sums: [StorageCategory: Int64] = [:]
        for usage in usages { sums[usage.location.category, default: 0] += usage.bytes }
        return sums.map { CategoryTotal(category: $0.key, bytes: $0.value) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }
}
