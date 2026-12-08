import Foundation

/// Finds node_modules, build folders and virtual environments inside the user's project folders.
/// Read-only. Never descends into a matched artifact and skips Library, .git and app bundles.
public struct ProjectArtifactScanner: ScanEngine {
    struct Candidate: Equatable {
        let url: URL
        let rule: ArtifactRule
        /// Newest modification among the project's own entries (excluding artifact folders).
        let lastActivity: Date?
    }

    private let fileSystem: FileSystemService
    private let rootsProvider: @Sendable () -> [URL]
    private let rules: [ArtifactRule]
    private let maxDepth: Int
    private let maxConcurrency: Int

    public init(fileSystem: FileSystemService = LocalFileSystemService(),
                rootsProvider: @escaping @Sendable () -> [URL],
                rules: [ArtifactRule] = ProjectArtifactRules.all,
                maxDepth: Int = 6,
                maxConcurrency: Int = 4) {
        self.fileSystem = fileSystem
        self.rootsProvider = rootsProvider
        self.rules = rules
        self.maxDepth = maxDepth
        self.maxConcurrency = max(1, maxConcurrency)
    }

    public var scannableCount: Int { rules.count }

    static let skippedDirectoryNamesLowercased: Set<String> = ["library", ".git", ".trash", "node_modules", "applications"]

    static func shouldDescend(into name: String) -> Bool {
        if skippedDirectoryNamesLowercased.contains(name.lowercased()) { return false }
        if name.hasPrefix(".") { return false }
        return !PathSafety.packageExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    static func findCandidates(roots: [URL], rules: [ArtifactRule], maxDepth: Int,
                               fileSystem: FileSystemService) async -> [Candidate] {
        let artifactNames = Set(rules.map(\.folderName))
        var candidates: [Candidate] = []
        var seenCandidates = Set<String>()
        var seenDirectories = Set<String>()
        var stack: [(url: URL, depth: Int)] = roots.map { ($0.resolvingSymlinksInPath().standardizedFileURL, 0) }
        var visited = 0

        while let (directory, depth) = stack.popLast() {
            if Task.isCancelled { break }
            guard seenDirectories.insert(directory.path).inserted else { continue }
            visited += 1
            if visited % 64 == 0 { await Task.yield() }
            guard let entries = try? fileSystem.contentsOfDirectory(at: directory) else { continue }
            let names = Set(entries.map { $0.url.lastPathComponent })

            for entry in entries where entry.isDirectory && !entry.isSymbolicLink {
                let name = entry.url.lastPathComponent
                if let rule = rules.first(where: { $0.matches(folder: entry.url, siblingNames: names, fileSystem: fileSystem) }) {
                    guard seenCandidates.insert(entry.url.path).inserted else { continue }
                    let activity = entries
                        .filter { !artifactNames.contains($0.url.lastPathComponent) && $0.url.lastPathComponent != ".DS_Store" }
                        .compactMap(\.modificationDate).max()
                    candidates.append(Candidate(url: entry.url, rule: rule, lastActivity: activity))
                    continue   // never descend into an artifact
                }
                if depth < maxDepth, shouldDescend(into: name) {
                    stack.append((entry.url, depth + 1))
                }
            }
        }
        return candidates
    }

    public func scan() -> AsyncStream<ScanBatch> {
        let fileSystem = fileSystem
        let roots = rootsProvider()
        let rules = rules
        let maxDepth = maxDepth
        let limit = maxConcurrency

        return AsyncStream { continuation in
            let task = Task {
                let candidates = await Self.findCandidates(roots: roots, rules: rules, maxDepth: maxDepth,
                                                           fileSystem: fileSystem)
                var itemsByRule: [String: [CleanupItem]] = [:]
                await withTaskGroup(of: (String, CleanupItem?).self) { group in
                    var iterator = candidates.makeIterator()
                    func addNext(_ group: inout TaskGroup<(String, CleanupItem?)>) -> Bool {
                        guard let candidate = iterator.next() else { return false }
                        group.addTask {
                            guard let size = try? await fileSystem.allocatedSize(of: candidate.url), size.bytes > 0 else {
                                return (candidate.rule.id, nil)
                            }
                            let item = CleanupItem(url: candidate.url, locationID: candidate.rule.id,
                                                   locationName: candidate.rule.name, category: candidate.rule.category,
                                                   bytes: size.bytes, fileCount: size.fileCount,
                                                   modificationDate: candidate.lastActivity)
                            return (candidate.rule.id, item)
                        }
                        return true
                    }
                    var running = 0
                    while running < limit, addNext(&group) { running += 1 }
                    while let (ruleID, item) = await group.next() {
                        if let item { itemsByRule[ruleID, default: []].append(item) }
                        if Task.isCancelled { group.cancelAll(); continue }
                        _ = addNext(&group)
                    }
                }
                if !Task.isCancelled {
                    for rule in rules {
                        let items = (itemsByRule[rule.id] ?? []).sorted { $0.bytes > $1.bytes }
                        continuation.yield(ScanBatch(location: rule.location, items: items))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Approves a project artifact only if every check passes. Runs right before removal.
public struct ProjectArtifactGuard: CleanupValidating {
    private let rules: [String: ArtifactRule]
    private let home: URL
    private let rootsProvider: @Sendable () -> [URL]

    static let forbiddenAncestorsLowercased: Set<String> = ["node_modules", ".git", "library", ".trash"]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                rootsProvider: @escaping @Sendable () -> [URL],
                rules: [ArtifactRule] = ProjectArtifactRules.all) {
        self.home = home
        self.rootsProvider = rootsProvider
        self.rules = Dictionary(rules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func validate(_ item: CleanupItem) throws -> ValidatedItem {
        guard let rule = rules[item.locationID] else { throw SafetyViolation.locationNotAllowed }
        try PathSafety.checkRawURL(item.url)
        guard let type = PathSafety.fileType(at: item.url) else { throw SafetyViolation.notFound }
        if type == .typeSymbolicLink { throw SafetyViolation.isSymbolicLink }
        guard type == .typeDirectory, item.url.lastPathComponent == rule.folderName else {
            throw SafetyViolation.outsideAllowedRoot
        }

        let resolved = PathSafety.resolvedKeepingLast(item.url)
        let parent = resolved.deletingLastPathComponent()

        // The marker proves this folder belongs to a real project of the right ecosystem.
        let hasMarker: Bool
        if let inside = rule.insideMarker {
            hasMarker = FileManager.default.fileExists(atPath: resolved.appendingPathComponent(inside).path)
        } else {
            hasMarker = rule.siblingMarkers.contains {
                FileManager.default.fileExists(atPath: parent.appendingPathComponent($0).path)
            }
        }
        guard hasMarker else { throw SafetyViolation.outsideAllowedRoot }

        let parts = resolved.pathComponents
        let roots = rootsProvider().compactMap { try? ScanRootValidator.validate($0, home: home).pathComponents }
        guard let root = roots.first(where: { parts.starts(with: $0) && parts.count > $0.count }) else {
            throw SafetyViolation.outsideAllowedRoot
        }
        let between = parts.dropFirst(root.count).dropLast()
        guard !between.contains(where: { Self.forbiddenAncestorsLowercased.contains($0.lowercased()) }) else {
            throw SafetyViolation.outsideAllowedRoot
        }
        return ValidatedItem(item: item, resolvedURL: resolved)
    }
}
