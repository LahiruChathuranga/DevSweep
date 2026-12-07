import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class LargeFilesViewModel {
    static let thresholdOptions: [(label: String, bytes: Int64)] = [
        ("50 MB", 50_000_000),
        ("100 MB", 100_000_000),
        ("250 MB", 250_000_000),
        ("500 MB", 500_000_000),
        ("1 GB", 1_000_000_000)
    ]

    let scan: SmartScanViewModel
    private let settings: LargeFileSettings

    var selectedKind: LargeFileKind? = nil
    var minimumBytes: Int64 {
        didSet {
            settings.minimumBytes = minimumBytes
        }
    }

    init(scan: SmartScanViewModel, settings: LargeFileSettings) {
        self.scan = scan
        self.settings = settings
        self.minimumBytes = settings.minimumBytes
    }

    var allItems: [CleanupItem] { scan.allItems }

    var availableKinds: [LargeFileKind] {
        let present = Set(allItems.map { LargeFileKind.kind(for: $0.url) })
        return LargeFileKind.allCases.filter { present.contains($0) }
    }

    var filteredItems: [CleanupItem] {
        guard let selectedKind else { return allItems }
        return allItems.filter { LargeFileKind.kind(for: $0.url) == selectedKind }
    }

    var filteredBytes: Int64 {
        filteredItems.reduce(0) { $0 + $1.bytes }
    }

    func syncThreshold() {
        let current = settings.minimumBytes
        if current != minimumBytes {
            minimumBytes = current
        }
    }

    func setThreshold(_ bytes: Int64) {
        guard bytes != minimumBytes else { return }
        minimumBytes = bytes
        if scan.phase == .ready || scan.phase == .done {
            selectedKind = nil
            scan.startScan()
        }
    }
}
