import Foundation

public struct SizeResult: Sendable, Equatable {
    public let bytes: Int64
    public let fileCount: Int
    public let hadAccessErrors: Bool

    public init(bytes: Int64, fileCount: Int, hadAccessErrors: Bool) {
        self.bytes = bytes
        self.fileCount = fileCount
        self.hadAccessErrors = hadAccessErrors
    }
}

public struct DirectoryEntry: Sendable, Equatable {
    public let url: URL
    public let isSymbolicLink: Bool
    public let isDirectory: Bool
    public let modificationDate: Date?

    public init(url: URL, isSymbolicLink: Bool, isDirectory: Bool, modificationDate: Date?) {
        self.url = url
        self.isSymbolicLink = isSymbolicLink
        self.isDirectory = isDirectory
        self.modificationDate = modificationDate
    }
}

public enum FileSystemError: Error, Equatable {
    case notFound
    case volumeInfoUnavailable
}

/// Read-only file system access. Deletion lives in the Cleanup Engine, not here.
public protocol FileSystemService: Sendable {
    func itemExists(at url: URL) -> Bool
    /// Total allocated (on-disk) size of a file or directory tree. Hard-linked files are
    /// counted once. Cancellation-aware.
    func allocatedSize(of url: URL) async throws -> SizeResult
    func volumeInfo(for url: URL) throws -> VolumeInfo
    /// Direct children (including hidden items). Symbolic links are reported, not followed.
    func contentsOfDirectory(at url: URL) throws -> [DirectoryEntry]
}

public struct LocalFileSystemService: FileSystemService {
    public init() {}

    public func itemExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    public func allocatedSize(of url: URL) async throws -> SizeResult {
        guard itemExists(at: url) else { throw FileSystemError.notFound }

        let keys: [URLResourceKey] = [
            .isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .linkCountKey
        ]
        let keySet = Set(keys)

        // A single file.
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if !isDir.boolValue {
            let values = try? url.resourceValues(forKeys: keySet)
            let size = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
            return SizeResult(bytes: size, fileCount: 1, hadAccessErrors: false)
        }

        // Thread-safe flag box so the enumerator error handler can record failures.
        final class ErrorFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var _value = false
            var value: Bool {
                get { lock.withLock { _value } }
                set { lock.withLock { _value = newValue } }
            }
        }
        let flag = ErrorFlag()

        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in flag.value = true; return true }
        ) else {
            return SizeResult(bytes: 0, fileCount: 0, hadAccessErrors: true)
        }

        var total: Int64 = 0
        var count = 0
        var iterations = 0
        // Identifiers of multiply-linked files already counted (pnpm store, npm cacache...).
        var seenLinked = Set<NSObject>()
        // nextObject() is used because makeIterator is unavailable in async contexts.
        while let item = enumerator.nextObject() as? URL {
            iterations += 1
            if iterations % 512 == 0 {
                try Task.checkCancellation()
                if iterations % 8192 == 0 { await Task.yield() }
            }
            guard let values = try? item.resourceValues(forKeys: keySet) else {
                flag.value = true
                continue
            }
            guard values.isRegularFile == true else { continue }
            if (values.linkCount ?? 1) > 1 {
                if let id = (try? item.resourceValues(forKeys: [.fileResourceIdentifierKey]))?
                    .fileResourceIdentifier as? NSObject {
                    if !seenLinked.insert(id).inserted { count += 1; continue }
                }
            }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            count += 1
        }
        return SizeResult(bytes: total, fileCount: count, hadAccessErrors: flag.value)
    }

    public func volumeInfo(for url: URL) throws -> VolumeInfo {
        let values = try url.resourceValues(forKeys: [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey
        ])
        guard let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage else {
            throw FileSystemError.volumeInfoUnavailable
        }
        return VolumeInfo(name: values.volumeName ?? "Macintosh HD",
                          totalBytes: Int64(total), availableBytes: available)
    }

    public func contentsOfDirectory(at url: URL) throws -> [DirectoryEntry] {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey]
        let children = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: [])
        return children.map { child in
            let values = try? child.resourceValues(forKeys: Set(keys))
            return DirectoryEntry(url: child,
                                  isSymbolicLink: values?.isSymbolicLink ?? false,
                                  isDirectory: values?.isDirectory ?? false,
                                  modificationDate: values?.contentModificationDate)
        }
    }
}
