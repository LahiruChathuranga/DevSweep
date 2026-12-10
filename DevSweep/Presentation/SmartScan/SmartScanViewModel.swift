import Foundation
import Observation
import DevSweepKit

struct ScanGroup: Identifiable, Equatable {
    let location: DevLocation
    let items: [CleanupItem]
    var id: String { location.id }
    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

@MainActor
@Observable
final class SmartScanViewModel {
    enum Phase: Equatable { case idle, scanning, ready, cleaning, done }

    private(set) var phase: Phase = .idle
    private(set) var groups: [ScanGroup] = []
    private(set) var selection: Set<String> = []
    private(set) var completedLocations = 0
    private(set) var cleanupProgress: (done: Int, total: Int) = (0, 0)
    private(set) var cleaningItemName: String?
    private(set) var cleaningTotalBytes: Int64 = 0
    private(set) var lastReport: CleanupReport?
    private(set) var historyError: String?
    var isConfirmationPresented = false
    private(set) var isXcodeRunning = false
    private(set) var runningApps: [RunningDevApp] = []
    private var lastInteractedID: String?

    private let scanEngine: any ScanEngine
    private let cleanupEngine: any CleanupExecuting
    private let history: any CleanupHistoryStoring
    private let xcodeMonitor: (any XcodeProcessMonitoring)?
    private let runningAppsMonitor: (any RunningAppsMonitoring)?
    private let onHistoryUpdated: (@MainActor () async -> Void)?
    private var scanTask: Task<Void, Never>?

    init(scanEngine: any ScanEngine, cleanupEngine: any CleanupExecuting, history: any CleanupHistoryStoring,
         xcodeMonitor: (any XcodeProcessMonitoring)? = nil,
         runningAppsMonitor: (any RunningAppsMonitoring)? = nil,
         onHistoryUpdated: (@MainActor () async -> Void)? = nil) {
        self.scanEngine = scanEngine
        self.cleanupEngine = cleanupEngine
        self.history = history
        self.xcodeMonitor = xcodeMonitor
        self.runningAppsMonitor = runningAppsMonitor
        self.onHistoryUpdated = onHistoryUpdated
    }

    func refreshXcodeStatus() {
        let apps = runningAppsMonitor?.runningApps() ?? []
        runningApps = apps
        let xcodeFromApps = apps.contains { $0.bundleIdentifier == DevAppCatalog.xcode.bundleIdentifier }
        isXcodeRunning = (xcodeMonitor?.isXcodeRunning ?? false) || xcodeFromApps
    }

    /// Running developer apps that actually overlap with the scanned items on this screen.
    var relevantRunningApps: [RunningDevApp] {
        var apps = runningApps
        if isXcodeRunning && !apps.contains(where: { $0.bundleIdentifier == DevAppCatalog.xcode.bundleIdentifier }) {
            apps.insert(DevAppCatalog.xcode, at: 0)
        }
        return DevAppCatalog.relevantApps(running: apps, for: allItems)
    }

    /// Warnings shown in the confirmation sheet for the current selection.
    var confirmationWarnings: [String] {
        var warnings = CleanupWarnings.warnings(for: selectedItems, xcodeRunning: isXcodeRunning)
        let selectedRunning = DevAppCatalog.relevantApps(running: runningApps, for: selectedItems)
            .filter { $0.bundleIdentifier != DevAppCatalog.xcode.bundleIdentifier }
        for app in selectedRunning {
            warnings.append("\(app.displayName) is running. Quit it before cleaning \(app.affectedHint).")
        }
        return warnings
    }

    var totalLocations: Int { scanEngine.scannableCount }
    var progress: Double {
        totalLocations == 0 ? 0 : min(1, Double(completedLocations) / Double(totalLocations))
    }
    var allItems: [CleanupItem] { groups.flatMap(\.items) }
    var totalBytes: Int64 { allItems.reduce(0) { $0 + $1.bytes } }
    var selectedItems: [CleanupItem] { allItems.filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.bytes } }

    func startScan() {
        guard phase != .scanning, phase != .cleaning else { return }
        refreshXcodeStatus()
        groups = []
        selection = []
        completedLocations = 0
        lastReport = nil
        historyError = nil
        phase = .scanning
        scanTask = Task { [scanEngine] in
            var collected: [ScanGroup] = []
            var pendingFlush = false
            var lastFlush = ContinuousClock.now
            let flushInterval: Duration = .milliseconds(80)

            for await batch in scanEngine.scan() {
                self.completedLocations += 1
                if !batch.items.isEmpty {
                    collected.append(ScanGroup(location: batch.location, items: batch.items))
                    pendingFlush = true
                    let now = ContinuousClock.now
                    if now - lastFlush >= flushInterval {
                        collected.sort { $0.bytes > $1.bytes }
                        self.groups = collected
                        pendingFlush = false
                        lastFlush = now
                    }
                }
            }
            if Task.isCancelled { return }
            if pendingFlush {
                collected.sort { $0.bytes > $1.bytes }
                self.groups = collected
            }
            self.phase = .ready
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        if phase == .scanning { phase = groups.isEmpty ? .idle : .ready }
    }

    func isSelected(_ item: CleanupItem) -> Bool { selection.contains(item.id) }

    func toggle(_ item: CleanupItem) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
        lastInteractedID = item.id
    }

    /// Toggles `item`, or selects the contiguous range from the last clicked item when Shift is held.
    func toggle(_ item: CleanupItem, shiftHeld: Bool, in orderedItems: [CleanupItem]) {
        guard shiftHeld,
              let anchorID = lastInteractedID,
              let start = orderedItems.firstIndex(where: { $0.id == anchorID }),
              let end = orderedItems.firstIndex(where: { $0.id == item.id }) else {
            toggle(item)
            return
        }
        let range = min(start, end)...max(start, end)
        let shouldSelect = !selection.contains(item.id)
        for index in range {
            let id = orderedItems[index].id
            if shouldSelect { selection.insert(id) } else { selection.remove(id) }
        }
        lastInteractedID = item.id
    }

    func deselect(_ item: CleanupItem) {
        selection.remove(item.id)
        if selection.isEmpty { isConfirmationPresented = false }
    }

    func setGroup(_ group: ScanGroup, selected: Bool) {
        let ids = Set(group.items.map(\.id))
        if selected { selection.formUnion(ids) } else { selection.subtract(ids) }
    }

    func isGroupFullySelected(_ group: ScanGroup) -> Bool {
        group.items.allSatisfy { selection.contains($0.id) }
    }

    var hasReviewRequiredGroups: Bool {
        groups.contains { $0.location.reclaimClass == .reviewRequired }
    }

    func selectAll() {
        selection = Set(allItems.map(\.id))
    }

    /// Selects only regenerable (safe) items, skipping review-required groups such as Xcode Archives.
    func selectAllSafe() {
        let safeIDs = groups
            .filter { $0.location.reclaimClass == .regenerable }
            .flatMap(\.items)
            .map(\.id)
        selection.formUnion(safeIDs)
    }

    func selectItems(_ items: [CleanupItem]) {
        selection.formUnion(items.map(\.id))
    }

    func selectStale(olderThanDays days: Int, now: Date = Date()) {
        let cutoff = TimeInterval(days) * 86_400
        let stale = allItems.filter { item in
            guard let date = item.modificationDate else { return false }
            return now.timeIntervalSince(date) >= cutoff
        }
        selection.formUnion(stale.map(\.id))
    }

    var hasProjectArtifacts: Bool {
        allItems.contains(where: \.isProjectArtifact)
    }

    func usageSummary(for item: CleanupItem) -> String? {
        groups.first(where: { $0.location.id == item.locationID })?.location.summary
    }

    func clearSelection() {
        selection = []
        lastInteractedID = nil
    }

    /// Opens the confirmation sheet. Nothing is removed until `confirmCleanup()`.
    func requestCleanup() {
        guard (phase == .ready || phase == .done), !selection.isEmpty else { return }
        refreshXcodeStatus()
        isConfirmationPresented = true
    }

    func cancelConfirmation() { isConfirmationPresented = false }

    func confirmCleanup() async {
        guard (phase == .ready || phase == .done), isConfirmationPresented else { return }
        isConfirmationPresented = false
        let plan = CleanupPlan(items: selectedItems).confirmed()
        phase = .cleaning
        cleanupProgress = (0, plan.items.count)
        cleaningTotalBytes = plan.totalBytes
        cleaningItemName = plan.items.first?.title
        let plannedItems = plan.items
        let report = await cleanupEngine.execute(plan) { done, total in
            Task { @MainActor in
                self.cleanupProgress = (done, total)
                self.cleaningItemName = done < plannedItems.count ? plannedItems[done].title : nil
            }
        }
        cleaningItemName = nil
        lastReport = report
        do {
            try await history.save(report)
            await onHistoryUpdated?()
        } catch {
            historyError = "Cleanup finished, but it could not be saved to history."
        }
        let removed = Set(report.removedItems.map(\.id))
        groups = groups.compactMap { group in
            let remaining = group.items.filter { !removed.contains($0.id) }
            return remaining.isEmpty ? nil : ScanGroup(location: group.location, items: remaining)
        }
        selection.subtract(removed)
        phase = .done
    }

    func dismissResult() { phase = groups.isEmpty ? .idle : .ready }
}
