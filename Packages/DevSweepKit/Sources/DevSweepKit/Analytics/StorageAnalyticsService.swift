import Foundation

public protocol StorageAnalyzing: Sendable {
    func volumeInfo() throws -> VolumeInfo
    /// Streams measured usages as each location finishes. Read-only; never modifies files.
    func scanDevelopmentLocations() -> AsyncStream<LocationUsage>
    var locationCount: Int { get }
}

public struct StorageAnalyticsService: StorageAnalyzing {
    private let fileSystem: FileSystemService
    private let homeDirectory: URL
    private let locations: [DevLocation]
    private let maxConcurrency: Int

    public init(fileSystem: FileSystemService = LocalFileSystemService(),
                homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
                locations: [DevLocation] = DevLocationCatalog.all,
                maxConcurrency: Int = 4) {
        self.fileSystem = fileSystem
        self.homeDirectory = homeDirectory
        self.locations = locations
        self.maxConcurrency = max(1, maxConcurrency)
    }

    public var locationCount: Int { locations.count }

    public func volumeInfo() throws -> VolumeInfo {
        try fileSystem.volumeInfo(for: URL(fileURLWithPath: "/"))
    }

    public func scanDevelopmentLocations() -> AsyncStream<LocationUsage> {
        let fileSystem = fileSystem
        let home = homeDirectory
        let locations = locations
        let limit = maxConcurrency

        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: LocationUsage?.self) { group in
                    var iterator = locations.makeIterator()
                    var running = 0

                    func addNext(_ group: inout TaskGroup<LocationUsage?>) -> Bool {
                        guard let location = iterator.next() else { return false }
                        group.addTask {
                            let url = home.appendingPathComponent(location.relativePath)
                            guard fileSystem.itemExists(at: url) else { return nil }
                            do {
                                let size = try await fileSystem.allocatedSize(of: url)
                                return LocationUsage(location: location, bytes: size.bytes,
                                                     fileCount: size.fileCount,
                                                     hadAccessErrors: size.hadAccessErrors)
                            } catch {
                                DevSweepLog.scan.error("Failed measuring \(location.id, privacy: .public): \(String(describing: error), privacy: .public)")
                                return nil
                            }
                        }
                        return true
                    }

                    while running < limit, addNext(&group) { running += 1 }
                    while let result = await group.next() {
                        if let result { continuation.yield(result) }
                        if Task.isCancelled { group.cancelAll(); continue }
                        _ = addNext(&group)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
