import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class HistoryViewModel {
    private(set) var records: [CleanupRecord] = []
    private(set) var totalBytes: Int64 = 0
    private(set) var errorMessage: String?
    private let store: any CleanupHistoryStoring

    init(store: any CleanupHistoryStoring) { self.store = store }

    func load() async {
        do {
            records = try await store.records()
            totalBytes = try await store.totalBytesRecovered()
            errorMessage = nil
        } catch {
            errorMessage = "Could not load cleanup history."
        }
    }

    func clear() async {
        do {
            try await store.clear()
            await load()
        } catch {
            errorMessage = "Could not clear history."
        }
    }
}
