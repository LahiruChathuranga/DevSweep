import Foundation
import SwiftData

@Model
final class CleanupRecordEntity {
    @Attribute(.unique) var id: UUID
    var date: Date
    var categoryNames: [String]
    var itemCount: Int
    var bytesRecovered: Int64
    var failedCount: Int
    var paths: [String]

    init(record: CleanupRecord) {
        id = record.id
        date = record.date
        categoryNames = record.categoryNames
        itemCount = record.itemCount
        bytesRecovered = record.bytesRecovered
        failedCount = record.failedCount
        paths = record.paths
    }

    var record: CleanupRecord {
        CleanupRecord(id: id, date: date, categoryNames: categoryNames, itemCount: itemCount,
                      bytesRecovered: bytesRecovered, failedCount: failedCount, paths: paths)
    }
}

public protocol CleanupHistoryStoring: Sendable {
    /// Persists a report. Reports with nothing trashed and nothing failed are not recorded.
    /// Returns the saved record, or nil when nothing was recorded.
    @discardableResult
    func save(_ report: CleanupReport) async throws -> CleanupRecord?
    /// Newest first.
    func records() async throws -> [CleanupRecord]
    func totalBytesRecovered() async throws -> Int64
    func clear() async throws
}

@ModelActor
public actor SwiftDataCleanupHistoryStore: CleanupHistoryStoring {
    public static func make(inMemory: Bool = false) throws -> SwiftDataCleanupHistoryStore {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        let container = try ModelContainer(for: CleanupRecordEntity.self, configurations: configuration)
        return SwiftDataCleanupHistoryStore(modelContainer: container)
    }

    @discardableResult
    public func save(_ report: CleanupReport) async throws -> CleanupRecord? {
        guard report.trashedCount > 0 || report.failedCount > 0 else { return nil }
        let names = Array(Set(report.trashedItems.map(\.locationName))).sorted()
        let record = CleanupRecord(date: report.date, categoryNames: names,
                                   itemCount: report.trashedCount,
                                   bytesRecovered: report.bytesRecovered,
                                   failedCount: report.failedCount,
                                   paths: report.trashedItems.map { $0.url.path })
        modelContext.insert(CleanupRecordEntity(record: record))
        try modelContext.save()
        return record
    }

    public func records() async throws -> [CleanupRecord] {
        let descriptor = FetchDescriptor<CleanupRecordEntity>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return try modelContext.fetch(descriptor).map(\.record)
    }

    public func totalBytesRecovered() async throws -> Int64 {
        try modelContext.fetch(FetchDescriptor<CleanupRecordEntity>()).reduce(0) { $0 + $1.bytesRecovered }
    }

    public func clear() async throws {
        try modelContext.delete(model: CleanupRecordEntity.self)
        try modelContext.save()
    }
}
