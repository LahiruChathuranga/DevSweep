import Testing
import Foundation
import DevSweepKit
@testable import DevSweep

// MARK: - Fakes

private final class StubSimulatorService: SimulatorServicing, @unchecked Sendable {
    private let lock = NSLock()
    var devices: [SimulatorDevice]
    var runtimes: [SimulatorRuntime] = []
    var failDevices = false
    var failRuntimes = false
    private var _deleted: [[String]] = []
    private var _deletedRuntimes: [[String]] = []
    private var _confirmations: [CleanupConfirmation?] = []
    var deleted: [[String]] { lock.withLock { _deleted } }
    var deletedRuntimes: [[String]] { lock.withLock { _deletedRuntimes } }
    var confirmations: [CleanupConfirmation?] { lock.withLock { _confirmations } }

    init(devices: [SimulatorDevice]) { self.devices = devices }

    func listDevices() async throws -> [SimulatorDevice] {
        if failDevices { throw SimulatorError.commandFailed("x") }
        return lock.withLock { devices }
    }
    func listRuntimes() async throws -> [SimulatorRuntime] {
        if failRuntimes { throw SimulatorError.unreadableOutput }
        return runtimes
    }
    func delete(_ toDelete: [SimulatorDevice], confirmation: CleanupConfirmation?) async -> CleanupReport {
        lock.withLock {
            _deleted.append(toDelete.map(\.udid))
            _confirmations.append(confirmation)
            devices.removeAll { d in toDelete.contains { $0.udid == d.udid } }
        }
        return CleanupReport(date: Date(), results: toDelete.map {
            CleanupItemResult(item: CleanupItem(url: $0.directory, locationID: "sim.coreSimulator",
                                                locationName: "Simulator", category: .simulators,
                                                bytes: $0.bytes, fileCount: 0, modificationDate: nil),
                              outcome: .deleted)
        })
    }
    func deleteRuntimes(_ toDelete: [SimulatorRuntime], confirmation: CleanupConfirmation?) async -> CleanupReport {
        lock.withLock {
            _deletedRuntimes.append(toDelete.map(\.identifier))
            _confirmations.append(confirmation)
            runtimes.removeAll { r in toDelete.contains { $0.identifier == r.identifier } }
        }
        return CleanupReport(date: Date(), results: toDelete.map {
            CleanupItemResult(item: CleanupItem(url: URL(fileURLWithPath: "/Library/Developer/CoreSimulator/Images/\($0.identifier)"),
                                                locationID: "sim.runtime",
                                                locationName: "Simulator Runtime", category: .simulators,
                                                bytes: $0.sizeBytes, fileCount: 0, modificationDate: nil),
                              outcome: .deleted)
        })
    }
}

private actor StubHistory: CleanupHistoryStoring {
    var saved: [CleanupReport] = []
    var fail = false
    func setFail(_ v: Bool) { fail = v }
    func save(_ report: CleanupReport) async throws -> CleanupRecord? {
        if fail { throw NSError(domain: "x", code: 1) }
        saved.append(report); return nil
    }
    func records() async throws -> [CleanupRecord] { [] }
    func totalBytesRecovered() async throws -> Int64 { 0 }
    func clear() async throws {}
}

private struct StubMonitor: XcodeProcessMonitoring { var isXcodeRunning: Bool }

private struct OneBatchScan: ScanEngine {
    let batch: ScanBatch
    var scannableCount: Int { 1 }
    func scan() -> AsyncStream<ScanBatch> { AsyncStream { c in c.yield(batch); c.finish() } }
}

private struct NoopCleanup: CleanupExecuting {
    func execute(_ plan: CleanupPlan, progress: (@Sendable (Int, Int) -> Void)?) async -> CleanupReport {
        CleanupReport(date: Date(), results: [])
    }
}

private func device(_ n: Int, state: String = "Shutdown", available: Bool = true, bytes: Int64 = 100) -> SimulatorDevice {
    let udid = "00000000-0000-0000-0000-00000000000\(n)"
    return SimulatorDevice(udid: udid, name: "Device \(n)", runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
                           state: state, isAvailable: available, lastUsedAt: nil,
                           directory: URL(fileURLWithPath: "/tmp/sims/\(udid)"), bytes: bytes)
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
}

// MARK: - SimulatorsViewModel

@MainActor
@Suite("SimulatorsViewModel")
struct SimulatorsViewModelTests {
    private func make(_ devices: [SimulatorDevice], history: StubHistory = StubHistory())
    -> (SimulatorsViewModel, StubSimulatorService, StubHistory) {
        let service = StubSimulatorService(devices: devices)
        return (SimulatorsViewModel(service: service, history: history), service, history)
    }

    @Test func loadPopulatesDevicesAndRuntimes() async {
        let (model, service, _) = make([device(1, bytes: 10), device(2, available: false, bytes: 30)])
        service.runtimes = [SimulatorRuntime(identifier: "R", runtimeIdentifier: "", version: "1", build: "b",
                                             sizeBytes: 500, deletable: true, lastUsedAt: nil)]
        await model.load()
        #expect(model.phase == .ready)
        #expect(model.devices.count == 2)
        #expect(model.totalDeviceBytes == 40)
        #expect(model.runtimeBytes == 500)
        #expect(model.unavailableDevices.map(\.name) == ["Device 2"])
        #expect(model.runtimeError == nil)
    }

    @Test func deviceListFailureShowsError() async {
        let (model, service, _) = make([device(1)])
        service.failDevices = true
        await model.load()
        if case .failed = model.phase {} else { Issue.record("expected failed phase") }
        #expect(model.devices.isEmpty)
    }

    @Test func runtimeFailureDoesNotBlockDevices() async {
        let (model, service, _) = make([device(1)])
        service.failRuntimes = true
        await model.load()
        #expect(model.phase == .ready)
        #expect(model.runtimeError != nil)
        #expect(model.devices.count == 1)
    }

    @Test func runningDevicesCannotBeSelected() async {
        let booted = device(1, state: "Booted")
        let (model, _, _) = make([booted, device(2)])
        await model.load()
        #expect(!model.isSelectable(booted))
        model.toggle(booted)
        #expect(model.selection.isEmpty)
        model.toggle(device(2))
        #expect(model.isSelected(device(2)))
        model.toggle(device(2))
        #expect(model.selection.isEmpty)
    }

    @Test func selectUnavailableSkipsInUseAndAvailable() async {
        let (model, _, _) = make([device(1), device(2, available: false), device(3, state: "Booted", available: false)])
        await model.load()
        model.selectUnavailable()
        #expect(model.selection == [device(2).udid])
        #expect(model.selectedBytes == 100)
        model.clearSelection()
        #expect(model.selection.isEmpty)
    }

    @Test func requestDeleteNeedsSelectionAndCancelCloses() async {
        let (model, _, _) = make([device(1)])
        await model.load()
        model.requestDelete()
        #expect(!model.isConfirmationPresented)
        model.toggle(device(1))
        model.requestDelete()
        #expect(model.isConfirmationPresented)
        model.cancelConfirmation()
        #expect(!model.isConfirmationPresented)
    }

    @Test func nothingIsDeletedWithoutPresentedConfirmation() async {
        let (model, service, _) = make([device(1)])
        await model.load()
        model.toggle(device(1))
        await model.confirmDelete()
        #expect(service.deleted.isEmpty)
    }

    @Test func confirmedDeletionSendsConfirmationSavesHistoryAndReloads() async {
        let (model, service, history) = make([device(1), device(2)])
        await model.load()
        model.toggle(device(1))
        model.requestDelete()
        await model.confirmDelete()

        #expect(service.deleted == [[device(1).udid]])
        #expect(service.confirmations.first??.confirmedItemIDs == [device(1).cleanupID])
        #expect(await history.saved.count == 1)
        #expect(model.phase == .done)
        #expect(model.devices.map(\.udid) == [device(2).udid])
        #expect(model.selection.isEmpty)
        #expect(model.lastReport?.removedCount == 1)
        #expect(model.historyError == nil)
        model.dismissResult()
        #expect(model.phase == .ready)
    }

    @Test func canDeleteAgainDirectlyFromDonePhase() async {
        let (model, service, _) = make([device(1), device(2)])
        await model.load()
        model.toggle(device(1))
        model.requestDelete()
        await model.confirmDelete()
        #expect(model.phase == .done)

        model.toggle(device(2))
        model.requestDelete()
        #expect(model.isConfirmationPresented)
        await model.confirmDelete()
        #expect(service.deleted.count == 2)
        #expect(model.devices.isEmpty)
    }

    @Test func deletableRuntimeCanBeSelectedAndDeletedWhileProtectedCannot() async {
        let deletableID = "11111111-1111-1111-1111-111111111111"
        let protectedID = "22222222-2222-2222-2222-222222222222"
        let (model, service, _) = make([])
        service.runtimes = [
            SimulatorRuntime(identifier: deletableID, runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
                             version: "17.5", build: "21F79", sizeBytes: 7_000_000_000, deletable: true, lastUsedAt: nil),
            SimulatorRuntime(identifier: protectedID, runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0",
                             version: "26.0", build: "23A1", sizeBytes: 9_000_000_000, deletable: false, lastUsedAt: nil)
        ]
        await model.load()
        model.toggleRuntime(service.runtimes[1])
        #expect(!model.hasSelection)

        model.toggleRuntime(service.runtimes[0])
        #expect(model.isRuntimeSelected(service.runtimes[0]))
        #expect(model.totalSelectedBytes == 7_000_000_000)

        model.requestDelete()
        await model.confirmDelete()
        #expect(service.deletedRuntimes == [[deletableID]])
        #expect(model.runtimes.map(\.identifier) == [protectedID])
    }

    @Test func historyFailureIsSurfaced() async {
        let history = StubHistory()
        await history.setFail(true)
        let (model, _, _) = make([device(1)], history: history)
        await model.load()
        model.toggle(device(1))
        model.requestDelete()
        await model.confirmDelete()
        #expect(model.historyError != nil)
        #expect(model.phase == .done)
    }
}

// MARK: - Xcode status and warnings in SmartScanViewModel

@MainActor
@Suite("SmartScanViewModel Xcode behavior")
struct XcodeScanViewModelTests {
    private func archiveItem() -> CleanupItem {
        CleanupItem(url: URL(fileURLWithPath: "/t/A.xcarchive"), locationID: "xcode.archives", locationName: "Archives",
                    category: .xcode, bytes: 5, fileCount: 1, modificationDate: nil)
    }
    private func derivedItem() -> CleanupItem {
        CleanupItem(url: URL(fileURLWithPath: "/t/P"), locationID: "xcode.derivedData", locationName: "DerivedData",
                    category: .xcode, bytes: 5, fileCount: 1, modificationDate: nil)
    }
    private func model(running: Bool, items: [CleanupItem]) -> SmartScanViewModel {
        let location = DevLocation(id: "xcode.derivedData", name: "x", category: .xcode, relativePath: "x",
                                   reclaimClass: .regenerable, summary: "")
        return SmartScanViewModel(scanEngine: OneBatchScan(batch: ScanBatch(location: location, items: items)),
                                  cleanupEngine: NoopCleanup(), history: StubHistory(),
                                  xcodeMonitor: StubMonitor(isXcodeRunning: running))
    }

    @Test func xcodeStatusIsRefreshedOnScan() async throws {
        let m = model(running: true, items: [derivedItem()])
        #expect(!m.isXcodeRunning)
        m.startScan()
        #expect(m.isXcodeRunning)
    }

    @Test func noMonitorMeansNotRunning() {
        let m = SmartScanViewModel(scanEngine: OneBatchScan(batch: ScanBatch(
            location: DevLocation(id: "a", name: "a", category: .node, relativePath: "a", reclaimClass: .regenerable, summary: ""),
            items: [])), cleanupEngine: NoopCleanup(), history: StubHistory())
        m.refreshXcodeStatus()
        #expect(!m.isXcodeRunning)
    }

    @Test func confirmationWarningsReflectSelectionAndXcodeState() async throws {
        let m = model(running: true, items: [derivedItem(), archiveItem()])
        m.startScan()
        try await waitUntil { m.phase == .ready }
        #expect(m.confirmationWarnings.isEmpty)           // nothing selected
        m.toggle(m.allItems.first { $0.locationID == "xcode.derivedData" }!)
        m.requestCleanup()
        #expect(m.confirmationWarnings.count == 1)
        m.cancelConfirmation()
        m.toggle(m.allItems.first { $0.locationID == "xcode.archives" }!)
        #expect(m.confirmationWarnings.count == 2)
    }

    @Test func xcodeNotRunningGivesNoDerivedDataWarning() async throws {
        let m = model(running: false, items: [derivedItem()])
        m.startScan()
        try await waitUntil { m.phase == .ready }
        m.toggle(m.allItems[0])
        #expect(m.confirmationWarnings.isEmpty)
    }
}
