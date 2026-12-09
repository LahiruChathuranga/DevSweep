import Foundation

public enum DiskHealthLevel: String, Codable, Sendable, Equatable {
    case healthy
    case warning
    case critical

    public var label: String {
        switch self {
        case .healthy: "Healthy"
        case .warning: "Getting Full"
        case .critical: "Low Disk Space"
        }
    }
}

public struct WidgetCategorySlice: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let bytes: Int64

    public init(id: String, name: String, bytes: Int64) {
        self.id = id
        self.name = name
        self.bytes = bytes
    }
}

/// Lightweight snapshot shared between the DevSweep app, Menu Bar monitor, and WidgetKit extension.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public static let appGroupID = "BK5748GW3W.com.devsweep.shared"

    public let volumeName: String
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let developmentBytes: Int64
    public let potentialCleanupBytes: Int64
    public let reviewRequiredBytes: Int64
    public let topCategories: [WidgetCategorySlice]
    public let totalRecoveredBytes: Int64
    public let lastScanDate: Date?
    public let warningThresholdBytes: Int64

    public init(volumeName: String,
                totalBytes: Int64,
                availableBytes: Int64,
                developmentBytes: Int64,
                potentialCleanupBytes: Int64,
                reviewRequiredBytes: Int64,
                topCategories: [WidgetCategorySlice],
                totalRecoveredBytes: Int64,
                lastScanDate: Date?,
                warningThresholdBytes: Int64 = 25_000_000_000) {
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.developmentBytes = developmentBytes
        self.potentialCleanupBytes = potentialCleanupBytes
        self.reviewRequiredBytes = reviewRequiredBytes
        self.topCategories = topCategories
        self.totalRecoveredBytes = totalRecoveredBytes
        self.lastScanDate = lastScanDate
        self.warningThresholdBytes = max(1, warningThresholdBytes)
    }

    public var usedBytes: Int64 { max(0, totalBytes - availableBytes) }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(usedBytes) / Double(totalBytes)))
    }

    public var devFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(usedFraction, max(0, Double(developmentBytes) / Double(totalBytes)))
    }

    public var healthLevel: DiskHealthLevel {
        let criticalBytes: Int64 = min(10_000_000_000, warningThresholdBytes / 2)
        if usedFraction >= 0.90 || (totalBytes > 0 && availableBytes <= criticalBytes) {
            return .critical
        }
        if usedFraction >= 0.80 || (totalBytes > 0 && availableBytes <= warningThresholdBytes) {
            return .warning
        }
        return .healthy
    }

    /// Returns a copy with updated live disk volume numbers while keeping the cached dev breakdown.
    public func withLiveVolume(_ volume: VolumeInfo) -> WidgetSnapshot {
        WidgetSnapshot(
            volumeName: volume.name,
            totalBytes: volume.totalBytes,
            availableBytes: volume.availableBytes,
            developmentBytes: developmentBytes,
            potentialCleanupBytes: potentialCleanupBytes,
            reviewRequiredBytes: reviewRequiredBytes,
            topCategories: topCategories,
            totalRecoveredBytes: totalRecoveredBytes,
            lastScanDate: lastScanDate,
            warningThresholdBytes: warningThresholdBytes
        )
    }

    public static func placeholder() -> WidgetSnapshot {
        WidgetSnapshot(
            volumeName: "Macintosh HD",
            totalBytes: 512_000_000_000,
            availableBytes: 100_000_000_000,
            developmentBytes: 137_200_000_000,
            potentialCleanupBytes: 56_600_000_000,
            reviewRequiredBytes: 80_600_000_000,
            topCategories: [
                WidgetCategorySlice(id: "simulators", name: "Simulators", bytes: 57_800_000_000),
                WidgetCategorySlice(id: "xcode", name: "Xcode", bytes: 56_200_000_000),
                WidgetCategorySlice(id: "mobile", name: "Mobile Toolchains", bytes: 11_800_000_000),
                WidgetCategorySlice(id: "node", name: "Node.js", bytes: 5_000_000_000),
                WidgetCategorySlice(id: "aiModels", name: "AI Models", bytes: 4_800_000_000)
            ],
            totalRecoveredBytes: 142_800_000_000,
            lastScanDate: Date(),
            warningThresholdBytes: 25_000_000_000
        )
    }
}

/// Persists `WidgetSnapshot` via App Group `UserDefaults` (cfprefsd IPC works reliably between
/// the non-sandboxed DevSweep app and the sandboxed WidgetKit extension), with an optional file URL for tests.
public struct WidgetSnapshotStore: @unchecked Sendable {
    private static let defaultsKey = "devsweep.widgetSnapshot.v1"

    private let fileURL: URL?
    private let defaults: UserDefaults?

    public init(fileURL: URL? = nil, appGroupID: String = WidgetSnapshot.appGroupID) {
        self.fileURL = fileURL
        self.defaults = fileURL == nil ? UserDefaults(suiteName: appGroupID) : nil
    }

    public func save(_ snapshot: WidgetSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        if let fileURL {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            return
        }

        if let defaults {
            defaults.set(data, forKey: Self.defaultsKey)
            defaults.synchronize()
        }
    }

    public func load() -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let fileURL {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            return try? decoder.decode(WidgetSnapshot.self, from: data)
        }

        if let data = defaults?.data(forKey: Self.defaultsKey),
           let decoded = try? decoder.decode(WidgetSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }
}
