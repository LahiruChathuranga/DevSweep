import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class OverviewViewModel {
    enum Phase: Equatable { case idle, scanning, finished, failed(String) }

    private(set) var volume: VolumeInfo?
    private(set) var usages: [LocationUsage] = []
    private(set) var phase: Phase = .idle
    private(set) var lastScanDate: Date?
    private(set) var completedLocations = 0

    private let analytics: any StorageAnalyzing
    var onScanCompleted: (@MainActor () -> Void)?
    private var scanTask: Task<Void, Never>?

    init(analytics: any StorageAnalyzing, onScanCompleted: (@MainActor () -> Void)? = nil) {
        self.analytics = analytics
        self.onScanCompleted = onScanCompleted
    }

    var summary: StorageSummary { StorageSummary(usages: usages) }
    var totalLocations: Int { analytics.locationCount }
    var isScanning: Bool { phase == .scanning }
    var progress: Double {
        totalLocations == 0 ? 0 : min(1, Double(completedLocations) / Double(totalLocations))
    }

    /// Lightweight live disk capacity refresh without re-scanning all developer folders.
    func refreshVolumeOnly() {
        if let updated = try? analytics.volumeInfo() {
            volume = updated
            onScanCompleted?()
        }
    }

    func refresh() {
        guard !isScanning else { return }
        do {
            volume = try analytics.volumeInfo()
        } catch {
            phase = .failed("Could not read disk capacity.")
            return
        }
        usages = []
        completedLocations = 0
        phase = .scanning

        scanTask = Task { [analytics] in
            var collected: [LocationUsage] = []
            for await usage in analytics.scanDevelopmentLocations() {
                collected.append(usage)
                self.completedLocations += 1
                self.usages = collected
            }
            if Task.isCancelled { return }
            self.completedLocations = self.totalLocations
            self.lastScanDate = Date()
            self.phase = .finished
            self.onScanCompleted?()
        }
    }

    func cancel() {
        scanTask?.cancel()
        scanTask = nil
        if isScanning { phase = .idle }
    }
}
