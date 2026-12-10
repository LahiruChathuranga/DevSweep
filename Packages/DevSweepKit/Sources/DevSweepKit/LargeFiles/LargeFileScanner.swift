import Foundation

public enum LargeFileKind: String, CaseIterable, Sendable, Identifiable {
    case video, audio, image, archive, diskImage, document, developer, aiModel, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .video: "Video"
        case .audio: "Audio"
        case .image: "Images"
        case .archive: "Archives"
        case .diskImage: "Disk Images"
        case .document: "Documents"
        case .developer: "Developer"
        case .aiModel: "AI Models"
        case .other: "Other"
        }
    }

    private static let table: [String: LargeFileKind] = {
        var map: [String: LargeFileKind] = [:]
        func add(_ kind: LargeFileKind, _ exts: [String]) { exts.forEach { map[$0] = kind } }
        add(.video, ["mov", "mp4", "m4v", "mkv", "avi", "wmv", "webm", "mpg", "mpeg", "prores"])
        add(.audio, ["wav", "aiff", "aif", "flac", "mp3", "m4a", "aac", "ogg"])
        add(.image, ["png", "jpg", "jpeg", "heic", "tiff", "tif", "psd", "raw", "dng", "cr2", "nef", "arw", "gif"])
        add(.archive, ["zip", "gz", "tgz", "tar", "7z", "rar", "bz2", "xz", "pkg"])
        add(.diskImage, ["dmg", "iso", "img", "vmdk", "vdi", "qcow2", "ipsw"])
        add(.document, ["pdf", "doc", "docx", "ppt", "pptx", "key", "pages", "numbers", "xls", "xlsx", "csv"])
        add(.developer, ["xcarchive", "ipa", "apk", "aab", "jar", "aar", "log", "sqlite", "db", "dsym", "hprof"])
        add(.aiModel, ["gguf", "safetensors", "ckpt", "onnx", "mlmodel", "mlpackage", "pt", "pth", "h5", "pb"])
        return map
    }()

    public static func kind(forExtension ext: String) -> LargeFileKind {
        table[ext.lowercased()] ?? .other
    }

    public static func kind(for url: URL) -> LargeFileKind { kind(forExtension: url.pathExtension) }
}

/// Thread-safe holder for the minimum size, shared between the UI and the scanner.
public final class LargeFileSettings: @unchecked Sendable {
    private let lock = NSLock()
    private var _minimumBytes: Int64

    public init(minimumBytes: Int64 = 100_000_000) { _minimumBytes = minimumBytes }

    public var minimumBytes: Int64 {
        get { lock.withLock { _minimumBytes } }
        set { lock.withLock { _minimumBytes = max(1, newValue) } }
    }
}

/// Finds large regular files. Skips hidden folders, Library, app/library packages and node_modules.
/// Read-only.
public struct LargeFileScanner: ScanEngine {
    public static let locationID = "large.file"

    public static let location = DevLocation(
        id: locationID, name: "Large Files", category: .largeFiles, relativePath: "",
        reclaimClass: .reviewRequired,
        summary: "Individual files above your size threshold. You decide what goes to the Trash.",
        itemMode: .children)

    private let home: URL
    private let rootsProvider: @Sendable () -> [URL]
    private let settings: LargeFileSettings
    private let maxResults: Int

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                rootsProvider: (@Sendable () -> [URL])? = nil,
                settings: LargeFileSettings = LargeFileSettings(),
                maxResults: Int = 500) {
        self.home = home
        self.rootsProvider = rootsProvider ?? { [home] in [home] }
        self.settings = settings
        self.maxResults = max(1, maxResults)
    }

    public var scannableCount: Int { 1 }

    public func scan() -> AsyncStream<ScanBatch> {
        let roots = rootsProvider()
        let threshold = settings.minimumBytes
        let maxResults = maxResults
        let libraryPath = home.resolvingSymlinksInPath().appendingPathComponent("Library").path

        return AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                let items = await Self.find(roots: roots, threshold: threshold, maxResults: maxResults,
                                            libraryPath: libraryPath)
                if !Task.isCancelled {
                    continuation.yield(ScanBatch(location: Self.location, items: items))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func find(roots: [URL], threshold: Int64, maxResults: Int, libraryPath: String) async -> [CleanupItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey,
                                      .fileAllocatedSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        let lowerLibraryPath = libraryPath.lowercased()
        var found: [CleanupItem] = []

        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            var finishedRoot = false
            while !finishedRoot {
                if Task.isCancelled { return [] }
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
                                || PathSafety.packageExtensions.contains(url.pathExtension.lowercased())
                                || (lower == "library" && url.resolvingSymlinksInPath().path.lowercased() == lowerLibraryPath) {
                                enumerator.skipDescendants()
                            }
                            continue
                        }
                        guard values.isRegularFile == true else { continue }
                        let bytes = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                        guard bytes >= threshold else { continue }
                        let kind = LargeFileKind.kind(for: url)
                        found.append(CleanupItem(url: url, locationID: locationID, locationName: kind.displayName,
                                                 category: .largeFiles, bytes: bytes, fileCount: 1,
                                                 modificationDate: values.contentModificationDate))
                        if found.count > maxResults * 2 {
                            found = Array(found.sorted { $0.bytes > $1.bytes }.prefix(maxResults))
                        }
                    }
                }
                await Task.yield()
            }
        }
        return Array(found.sorted { $0.bytes > $1.bytes }.prefix(maxResults))
    }
}

/// Approves a single regular file inside an allowed root. Never folders, symlinks, hidden paths,
/// Library, or anything inside an app or library package.
public struct LargeFileGuard: CleanupValidating {
    private let rootsProvider: @Sendable () -> [URL]

    public init(rootsProvider: @escaping @Sendable () -> [URL]) { self.rootsProvider = rootsProvider }

    public func validate(_ item: CleanupItem) throws -> ValidatedItem {
        guard item.locationID == LargeFileScanner.locationID else { throw SafetyViolation.locationNotAllowed }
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
                || (index == 0 && lower == "library")
                || PathSafety.packageExtensions.contains((name as NSString).pathExtension.lowercased())
        }
        guard !forbidden, !resolved.lastPathComponent.hasPrefix(".") else { throw SafetyViolation.outsideAllowedRoot }
        return ValidatedItem(item: item, resolvedURL: resolved)
    }
}
