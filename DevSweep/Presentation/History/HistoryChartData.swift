import Foundation
import DevSweepKit

struct RecoveryPoint: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let bytes: Int64
    let cumulativeBytes: Int64
}

struct CategoryRecoveryTotal: Identifiable, Equatable {
    let name: String
    let bytes: Int64
    var id: String { name }
}

enum HistoryChartData {
    /// Returns records sorted oldest-to-newest with running cumulative bytes recovered.
    static func timelinePoints(from records: [CleanupRecord]) -> [RecoveryPoint] {
        let sorted = records.sorted { $0.date < $1.date }
        var running: Int64 = 0
        return sorted.map { record in
            running += max(0, record.bytesRecovered)
            return RecoveryPoint(id: record.id, date: record.date,
                                 bytes: record.bytesRecovered, cumulativeBytes: running)
        }
    }

    /// Aggregates recovered bytes by category name (splits evenly when a record spans multiple categories).
    static func categoryTotals(from records: [CleanupRecord]) -> [CategoryRecoveryTotal] {
        var totals: [String: Int64] = [:]
        for record in records where record.bytesRecovered > 0 {
            let names = record.categoryNames.isEmpty ? ["Other"] : record.categoryNames
            let share = record.bytesRecovered / Int64(names.count)
            for name in names {
                totals[name, default: 0] += share
            }
        }
        return totals
            .map { CategoryRecoveryTotal(name: $0.key, bytes: $0.value) }
            .sorted { $0.bytes > $1.bytes }
    }

    static func largestCleanupBytes(from records: [CleanupRecord]) -> Int64 {
        records.map(\.bytesRecovered).max() ?? 0
    }
}
