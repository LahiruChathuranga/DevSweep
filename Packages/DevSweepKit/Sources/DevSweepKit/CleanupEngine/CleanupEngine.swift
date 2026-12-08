import Foundation

/// Moves an item to the Trash (recoverable). The only removal primitive DevSweep uses.
public protocol Trashing: Sendable {
    /// Returns the item's new location in the Trash when known.
    @discardableResult
    func moveToTrash(_ url: URL) throws -> URL?
}

public struct FileManagerTrasher: Trashing {
    public init() {}

    @discardableResult
    public func moveToTrash(_ url: URL) throws -> URL? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }
}

public protocol CleanupExecuting: Sendable {
    /// Executes a confirmed plan. `progress` receives (completed, total).
    func execute(_ plan: CleanupPlan,
                 progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport
}

/// Executes user-confirmed plans. Separate from scanning: it never discovers anything.
public struct CleanupEngine: CleanupExecuting {
    private let safetyGuard: any CleanupValidating
    private let trasher: any Trashing
    private let now: @Sendable () -> Date

    public init(safetyGuard: any CleanupValidating,
                trasher: any Trashing = FileManagerTrasher(),
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.safetyGuard = safetyGuard
        self.trasher = trasher
        self.now = now
    }

    public func execute(_ plan: CleanupPlan,
                        progress: (@Sendable (Int, Int) -> Void)? = nil) async -> CleanupReport {
        var results: [CleanupItemResult] = []
        let total = plan.items.count
        let confirmedIDs = plan.confirmation?.confirmedItemIDs ?? []

        for (index, item) in plan.items.enumerated() {
            let outcome = await Task.detached(priority: .userInitiated) {
                self.process(item, confirmed: confirmedIDs)
            }.value
            results.append(CleanupItemResult(item: item, outcome: outcome))
            progress?(index + 1, total)
        }
        let report = CleanupReport(date: now(), results: results)
        DevSweepLog.cleanup.info("Cleanup finished: \(report.trashedCount) trashed, \(report.rejectedCount) rejected, \(report.failedCount) failed")
        return report
    }

    private func process(_ item: CleanupItem, confirmed: Set<String>) -> CleanupOutcome {
        guard confirmed.contains(item.id) else { return .rejected(.notConfirmed) }
        do {
            let validated = try safetyGuard.validate(item)
            try trasher.moveToTrash(validated.resolvedURL)
            DevSweepLog.cleanup.info("Trashed \(item.locationID, privacy: .public) item (\(item.bytes) bytes)")
            return .trashed
        } catch let violation as SafetyViolation {
            DevSweepLog.cleanup.error("Rejected \(item.locationID, privacy: .public): \(String(describing: violation), privacy: .public)")
            return .rejected(violation)
        } catch {
            DevSweepLog.cleanup.error("Failed \(item.locationID, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }
}
