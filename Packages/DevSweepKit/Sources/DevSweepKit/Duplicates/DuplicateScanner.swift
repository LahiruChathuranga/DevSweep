import Foundation
import CryptoKit

/// Thread-safe holder for the minimum file size considered by `DuplicateScanner`.
public final class DuplicateSettings: @unchecked Sendable {
    private let lock = NSLock()
    private var _minimumBytes: Int64

    public init(minimumBytes: Int64 = 1_000_000) { _minimumBytes = max(1, minimumBytes) }

    public var minimumBytes: Int64 {
        get { lock.withLock { _minimumBytes } }
        set { lock.withLock { _minimumBytes = max(1, newValue) } }
    }
}

/// Three-stage read-only duplicate file finder (exact size -> 8 KB edge hash -> full streaming SHA-256).
/// Skips hidden files/folders, ~/Library, node_modules, .git, and app/library packages.
public struct DuplicateScanner: ScanEngine {
    public static let locationPrefix = "duplicate."

    private let home: URL
    private let rootsProvider: @Sendable () -> [URL]
    private let settings: DuplicateSettings
    private let maxGroups: Int

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                rootsProvider: (@Sendable () -> [URL])? = nil,
                settings: DuplicateSettings = DuplicateSettings(),
                maxGroups: Int = 200) {
        self.home = home
        self.rootsProvider = rootsProvider ?? { [home] in [home] }
        self.settings = settings
        self.maxGroups = max(1, maxGroups)
    }

    public var scannableCount: Int { 1 }

    public func scan() -> AsyncStream<ScanBatch> {
        let roots = rootsProvider()
        let threshold = settings.minimumBytes
        let maxGroups = maxGroups
        let libraryPath = home.resolvingSymlinksInPath().appendingPathComponent("Library").path

        return AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                let groups = await Self.findDuplicateGroups(roots: roots, threshold: threshold,
                                                            maxGroups: maxGroups, libraryPath: libraryPath)
                if !Task.isCancelled {
                    for group in groups {
                        continuation.yield(group)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private struct FileEntry {
        let url: URL
        let logicalBytes: Int64
        let allocatedBytes: Int64
        let modificationDate: Date?
    }

    static func findDuplicateGroups(roots: [URL], threshold: Int64, maxGroups: Int,
                                    libraryPath: String) async -> [ScanBatch] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isDirectoryKey, .fileSizeKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
            .contentModificationDateKey, .fileResourceIdentifierKey
        ]
        let keySet = Set(keys)
        let lowerLibraryPath = libraryPath.lowercased()
        var bySize: [Int64: [FileEntry]] = [:]
        var seenInodes = Set<NSObject>()

        // Stage 1: Group regular files by exact logical byte size.
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var finishedRoot = false
            while !finishedRoot {
                if Task.isCancelled { return [] }
                // Drain Obj-C bridged URL / URLResourceValues objects every 512 entries.
                autoreleasepool {
                    for _ in 0..<512 {
                        guard let url = enumerator.nextObject() as? URL else {
                            finishedRoot = true
                            return
                        }
                        guard let values = try? url.resourceValues(forKeys: keySet) else { continue }
                        if values.isDirectory == true {
                            let lower = url.lastPathComponent.lowercased()
                            if lower == "node_modules"
                                || lower == ".git"
                                || PathSafety.packageExtensions.contains(url.pathExtension.lowercased())
                                || (lower == "library" && url.resolvingSymlinksInPath().path.lowercased() == lowerLibraryPath) {
                                enumerator.skipDescendants()
                            }
                            continue
                        }
                        guard values.isRegularFile == true else { continue }
                        // Filter by threshold BEFORE tracking inodes to keep memory tiny.
                        let logical = Int64(values.fileSize ?? 0)
                        guard logical >= threshold else { continue }
                        if let inode = values.fileResourceIdentifier as? NSObject,
                           !seenInodes.insert(inode).inserted {
                            continue
                        }
                        let allocated = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? Int(logical))
                        bySize[logical, default: []].append(
                            FileEntry(url: url, logicalBytes: logical, allocatedBytes: allocated,
                                      modificationDate: values.contentModificationDate)
                        )
                    }
                }
                await Task.yield()
            }
        }
        seenInodes.removeAll(keepingCapacity: false)

        // Stage 2: Edge hash (first 4 KB + last 4 KB) for size collisions.
        var byPartial: [String: [FileEntry]] = [:]
        var hashedCount = 0
        for (_, entries) in bySize where entries.count >= 2 {
            if Task.isCancelled { return [] }
            for entry in entries {
                if Task.isCancelled { return [] }
                let partial = autoreleasepool {
                    partialHash(of: entry.url, fileSize: entry.logicalBytes)
                }
                if let partial {
                    byPartial["\(entry.logicalBytes)-\(partial)", default: []].append(entry)
                }
                hashedCount += 1
                if hashedCount % 32 == 0 { await Task.yield() }
            }
        }
        bySize.removeAll(keepingCapacity: false)

        // Stage 3: Full streaming SHA-256 for partial-hash collisions.
        var byFull: [String: [FileEntry]] = [:]
        for (_, entries) in byPartial where entries.count >= 2 {
            if Task.isCancelled { return [] }
            for entry in entries {
                if Task.isCancelled { return [] }
                let digest = autoreleasepool { fullSHA256(of: entry.url) }
                if let digest {
                    byFull[digest, default: []].append(entry)
                }
                await Task.yield()
            }
        }
        byPartial.removeAll(keepingCapacity: false)

        // Build ScanBatch per duplicate group, sorted by reclaimable waste descending.
        let batches: [(waste: Int64, batch: ScanBatch)] = byFull.compactMap { digest, entries in
            guard entries.count >= 2 else { return nil }
            // Sort oldest first so the original copy appears first.
            let sorted = entries.sorted {
                ($0.modificationDate ?? .distantFuture) < ($1.modificationDate ?? .distantFuture)
            }
            let shortHash = String(digest.prefix(10))
            let locID = "\(locationPrefix)\(shortHash)"
            let representativeName = sorted.first?.url.lastPathComponent ?? "Duplicate"
            let waste = Int64(sorted.count - 1) * (sorted.first?.allocatedBytes ?? 0)
            let location = DevLocation(
                id: locID,
                name: "\(representativeName) (\(sorted.count) copies)",
                category: .largeFiles,
                relativePath: "",
                reclaimClass: .reviewRequired,
                summary: "Byte-identical files (SHA-256 \(shortHash)…). Keep at least one copy.",
                itemMode: .children
            )
            let items = sorted.map { entry in
                CleanupItem(url: entry.url, locationID: locID, locationName: "Duplicate",
                            category: .largeFiles, bytes: entry.allocatedBytes, fileCount: 1,
                            modificationDate: entry.modificationDate)
            }
            return (waste, ScanBatch(location: location, items: items))
        }

        return Array(batches.sorted { $0.waste > $1.waste }.prefix(maxGroups).map(\.batch))
    }

    private static func partialHash(of url: URL, fileSize: Int64) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 4096
        if let head = try? handle.read(upToCount: chunkSize) {
            hasher.update(data: head)
        }
        if fileSize > Int64(chunkSize) {
            let offset = UInt64(max(0, fileSize - Int64(chunkSize)))
            try? handle.seek(toOffset: offset)
            if let tail = try? handle.read(upToCount: chunkSize) {
                hasher.update(data: tail)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func fullSHA256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 262_144 // 256 KB streaming buffer
        while true {
            if Task.isCancelled { return nil }
            let done: Bool = autoreleasepool {
                guard let data = try? handle.read(upToCount: chunkSize), !data.isEmpty else {
                    return true
                }
                hasher.update(data: data)
                return false
            }
            if done { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Approves a regular duplicate file inside an allowed root. Never folders, symlinks, hidden paths,
/// Library, node_modules, .git, or app/library packages.
public struct DuplicateFileGuard: CleanupValidating {
    private let rootsProvider: @Sendable () -> [URL]

    public init(rootsProvider: @escaping @Sendable () -> [URL]) { self.rootsProvider = rootsProvider }

    public func validate(_ item: CleanupItem) throws -> ValidatedItem {
        guard item.locationID.hasPrefix(DuplicateScanner.locationPrefix) else {
            throw SafetyViolation.locationNotAllowed
        }
        try PathSafety.checkRawURL(item.url)
        guard let type = PathSafety.fileType(at: item.url) else { throw SafetyViolation.notFound }
        if type == .typeSymbolicLink { throw SafetyViolation.isSymbolicLink }
        guard type == .typeRegular else { throw SafetyViolation.outsideAllowedRoot }

        let resolved = PathSafety.resolvedKeepingLast(item.url)
        let parts = resolved.pathComponents
        let roots = rootsProvider().map { $0.resolvingSymlinksInPath().standardizedFileURL.pathComponents }
        guard let root = roots.first(where: { $0.count > 1 && parts.starts(with: $0) && parts.count > $0.count }) else {
            throw SafetyViolation.outsideAllowedRoot
        }
        let between = Array(parts.dropFirst(root.count).dropLast())
        let forbidden = between.enumerated().contains { index, name in
            let lower = name.lowercased()
            return name.hasPrefix(".")
                || lower == "node_modules"
                || lower == ".git"
                || (index == 0 && lower == "library")
                || PathSafety.packageExtensions.contains((name as NSString).pathExtension.lowercased())
        }
        guard !forbidden, !resolved.lastPathComponent.hasPrefix(".") else {
            throw SafetyViolation.outsideAllowedRoot
        }
        return ValidatedItem(item: item, resolvedURL: resolved)
    }
}
