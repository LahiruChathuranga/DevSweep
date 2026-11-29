import Foundation
@testable import DevSweepKit

/// Temporary fake home folder for tests. Paths are symlink-resolved (/var -> /private/var).
struct TestSandbox {
    let home: URL

    init() throws {
        let raw = FileManager.default.temporaryDirectory
            .appendingPathComponent("DevSweepSandbox-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
        home = raw.resolvingSymlinksInPath()
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    @discardableResult
    func write(_ relative: String, bytes: Int = 1_000) throws -> URL {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(repeating: 0xCD, count: bytes).write(to: url)
        return url
    }

    @discardableResult
    func makeDirectory(_ relative: String) throws -> URL {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    static func item(_ url: URL, location: String = "xcode.derivedData", name: String = "DerivedData",
                     category: StorageCategory = .xcode, bytes: Int64 = 1_000) -> CleanupItem {
        CleanupItem(url: url, locationID: location, locationName: name, category: category,
                    bytes: bytes, fileCount: 1, modificationDate: nil)
    }
}

final class FakeTrasher: Trashing, @unchecked Sendable {
    private let lock = NSLock()
    private var _trashed: [URL] = []
    private let failing: Set<String>

    init(failingPaths: Set<String> = []) { failing = failingPaths }

    var trashed: [URL] { lock.withLock { _trashed } }

    func moveToTrash(_ url: URL) throws -> URL? {
        if failing.contains(url.path) {
            throw NSError(domain: "Fake", code: 1, userInfo: [NSLocalizedDescriptionKey: "boom"])
        }
        lock.withLock { _trashed.append(url) }
        return nil
    }
}

final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [[Int]] = []
    func add(_ a: Int, _ b: Int) { lock.withLock { _values.append([a, b]) } }
    var values: [[Int]] { lock.withLock { _values } }
}
