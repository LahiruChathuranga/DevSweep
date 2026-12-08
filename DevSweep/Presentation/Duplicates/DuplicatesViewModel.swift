import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class DuplicatesViewModel {
    static let thresholdOptions: [(label: String, bytes: Int64)] = [
        ("1 MB", 1_000_000),
        ("5 MB", 5_000_000),
        ("10 MB", 10_000_000),
        ("50 MB", 50_000_000),
        ("100 MB", 100_000_000)
    ]

    let scan: SmartScanViewModel
    private let settings: DuplicateSettings

    var minimumBytes: Int64 {
        didSet { settings.minimumBytes = minimumBytes }
    }

    init(scan: SmartScanViewModel, settings: DuplicateSettings) {
        self.scan = scan
        self.settings = settings
        self.minimumBytes = settings.minimumBytes
    }

    /// Only groups that still have at least 2 copies remaining.
    var activeGroups: [ScanGroup] {
        scan.groups.filter { $0.items.count >= 2 }
    }

    /// True if the user manually selected every single copy in at least one duplicate group.
    var hasFullySelectedGroup: Bool {
        activeGroups.contains { scan.isGroupFullySelected($0) }
    }

    /// Total reclaimable waste (assuming at least one copy in every group is kept).
    var reclaimableWasteBytes: Int64 {
        activeGroups.reduce(0) { sum, group in
            let sorted = group.items
            guard sorted.count > 1, let first = sorted.first else { return sum }
            return sum + first.bytes * Int64(sorted.count - 1)
        }
    }

    /// Selects every duplicate copy EXCEPT the oldest copy in each group so at least one copy is always kept.
    func selectExtraCopiesKeepingOldest() {
        scan.clearSelection()
        for group in activeGroups {
            for extra in group.items.dropFirst() {
                scan.toggle(extra)
            }
        }
    }

    func setThreshold(_ bytes: Int64) {
        guard bytes != minimumBytes else { return }
        minimumBytes = bytes
        if scan.phase == .ready || scan.phase == .done {
            scan.startScan()
        }
    }
}
