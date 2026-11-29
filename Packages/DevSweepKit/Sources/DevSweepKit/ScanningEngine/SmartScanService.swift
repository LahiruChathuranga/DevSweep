import Foundation

public struct ScanBatch: Sendable, Equatable {
    public let location: DevLocation
    public let items: [CleanupItem]

    public init(location: DevLocation, items: [CleanupItem]) {
        self.location = location
        self.items = items
    }
}

public protocol ScanEngine: Sendable {
    /// Number of locations that will be examined (for progress).
    var scannableCount: Int { get }
    /// Read-only. Emits one batch per location as it completes (including empty ones).
    func scan() -> AsyncStream<ScanBatch>
}

/// Finds removable items in development locations. Never modifies anything.
public struct SmartScanService: ScanEngine {
    private let fileSystem: FileSystemService
    private let homeDirectory: URL
    private let locations: [DevLocation]
    private let maxConcurrency: Int

    /// - Parameter includedClasses: which locations to offer. Smart Scan uses regenerable only;
    ///   the Xcode Cleaner also includes review-required Archives.
    public init(fileSystem: FileSystemService = LocalFileSystemService(),
                homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
                locations: [DevLocation] = DevLocationCatalog.all,
                includedClasses: Set<ReclaimClass> = [.regenerable],
                maxConcurrency: Int = 4) {
        self.fileSystem = fileSystem
        self.homeDirectory = homeDirectory
        self.locations = locations.filter { includedClasses.contains($0.reclaimClass) }
        self.maxConcurrency = max(1, maxConcurrency)
    }

    public var scannableCount: Int { locations.count }

    public func scan() -> AsyncStream<ScanBatch> {
        let fileSystem = fileSystem
        let home = homeDirectory
        let locations = locations
        let limit = maxConcurrency

        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: ScanBatch.self) { group in
                    var iterator = locations.makeIterator()
                    func addNext(_ group: inout TaskGroup<ScanBatch>) -> Bool {
                        guard let location = iterator.next() else { return false }
                        group.addTask {
                            let items = await Self.items(for: location, home: home, fileSystem: fileSystem)
                            return ScanBatch(location: location, items: items)
                        }
                        return true
                    }
                    var running = 0
                    while running < limit, addNext(&group) { running += 1 }
                    while let batch = await group.next() {
                        continuation.yield(batch)
                        if Task.isCancelled { group.cancelAll(); continue }
                        _ = addNext(&group)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func items(for location: DevLocation, home: URL,
                      fileSystem: FileSystemService) async -> [CleanupItem] {
        let root = home.appendingPathComponent(location.relativePath)
        guard fileSystem.itemExists(at: root) else { return [] }

        func makeItem(url: URL, modified: Date?) async -> CleanupItem? {
            guard let size = try? await fileSystem.allocatedSize(of: url), size.bytes > 0 else { return nil }
            return CleanupItem(url: url, locationID: location.id, locationName: location.name,
                               category: location.category, bytes: size.bytes,
                               fileCount: size.fileCount, modificationDate: modified)
        }

        func usable(_ entries: [DirectoryEntry]) -> [DirectoryEntry] {
            entries.filter { entry in
                guard !entry.isSymbolicLink, entry.url.lastPathComponent != ".DS_Store" else { return false }
                if let required = location.requiredPathExtension { return entry.url.pathExtension == required }
                return true
            }
        }

        var items: [CleanupItem] = []
        switch location.itemMode {
        case .whole:
            let modified = (try? root.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let item = await makeItem(url: root, modified: modified) { items.append(item) }
        case .children:
            guard let entries = try? fileSystem.contentsOfDirectory(at: root) else { return [] }
            for entry in usable(entries) {
                if Task.isCancelled { break }
                if let item = await makeItem(url: entry.url, modified: entry.modificationDate) {
                    items.append(item)
                }
            }
        case .grandchildren:
            guard let parents = try? fileSystem.contentsOfDirectory(at: root) else { return [] }
            for parent in parents where parent.isDirectory && !parent.isSymbolicLink {
                guard let entries = try? fileSystem.contentsOfDirectory(at: parent.url) else { continue }
                for entry in usable(entries) {
                    if Task.isCancelled { break }
                    if let item = await makeItem(url: entry.url, modified: entry.modificationDate) {
                        items.append(item)
                    }
                }
            }
        }
        return items.sorted { $0.bytes > $1.bytes }
    }
}
