import Foundation
import Observation
import DevSweepKit

@MainActor
@Observable
final class SimulatorsViewModel {
    enum Phase: Equatable { case idle, loading, ready, deleting, done, failed(String) }

    private(set) var phase: Phase = .idle
    private(set) var devices: [SimulatorDevice] = []
    private(set) var runtimes: [SimulatorRuntime] = []
    private(set) var runtimeError: String?
    private(set) var selection: Set<String> = []
    private(set) var runtimeSelection: Set<String> = []
    private(set) var lastReport: CleanupReport?
    private(set) var historyError: String?
    var isConfirmationPresented = false

    private let service: any SimulatorServicing
    private let history: any CleanupHistoryStoring
    private let onHistoryUpdated: (@MainActor () async -> Void)?

    init(service: any SimulatorServicing, history: any CleanupHistoryStoring,
         onHistoryUpdated: (@MainActor () async -> Void)? = nil) {
        self.service = service
        self.history = history
        self.onHistoryUpdated = onHistoryUpdated
    }

    var selectedDevices: [SimulatorDevice] { devices.filter { selection.contains($0.udid) } }
    var selectedBytes: Int64 { selectedDevices.reduce(0) { $0 + $1.bytes } }
    var selectedRuntimes: [SimulatorRuntime] { runtimes.filter { runtimeSelection.contains($0.identifier) } }
    var selectedRuntimeBytes: Int64 { selectedRuntimes.reduce(0) { $0 + $1.sizeBytes } }
    var totalSelectedBytes: Int64 { selectedBytes + selectedRuntimeBytes }
    var totalSelectedCount: Int { selectedDevices.count + selectedRuntimes.count }
    var hasSelection: Bool { !selection.isEmpty || !runtimeSelection.isEmpty }
    var unavailableDevices: [SimulatorDevice] { devices.filter { !$0.isAvailable } }
    var totalDeviceBytes: Int64 { devices.reduce(0) { $0 + $1.bytes } }
    var runtimeBytes: Int64 { runtimes.reduce(0) { $0 + $1.sizeBytes } }

    func load() async {
        guard phase != .loading, phase != .deleting else { return }
        phase = .loading
        selection = []
        runtimeSelection = []
        do {
            devices = try await service.listDevices()
        } catch {
            devices = []
            phase = .failed("Could not read simulators. Is Xcode installed and set up?")
            return
        }
        do {
            runtimes = try await service.listRuntimes()
            runtimeError = nil
        } catch {
            runtimes = []
            runtimeError = "Could not read installed runtimes."
        }
        phase = .ready
    }

    /// Devices that are running can never be selected.
    func isSelectable(_ device: SimulatorDevice) -> Bool { !device.isInUse }

    func isSelected(_ device: SimulatorDevice) -> Bool { selection.contains(device.udid) }

    func toggle(_ device: SimulatorDevice) {
        guard isSelectable(device) else { return }
        if selection.contains(device.udid) { selection.remove(device.udid) } else { selection.insert(device.udid) }
    }

    func isRuntimeSelectable(_ runtime: SimulatorRuntime) -> Bool { runtime.deletable }

    func isRuntimeSelected(_ runtime: SimulatorRuntime) -> Bool { runtimeSelection.contains(runtime.identifier) }

    func toggleRuntime(_ runtime: SimulatorRuntime) {
        guard isRuntimeSelectable(runtime) else { return }
        if runtimeSelection.contains(runtime.identifier) {
            runtimeSelection.remove(runtime.identifier)
        } else {
            runtimeSelection.insert(runtime.identifier)
        }
    }

    var deletableRuntimes: [SimulatorRuntime] { runtimes.filter(\.deletable) }

    func selectDeletableRuntimes() {
        runtimeSelection = Set(deletableRuntimes.map(\.identifier))
    }

    func selectUnavailable() {
        selection = Set(unavailableDevices.filter(isSelectable).map(\.udid))
    }

    func clearSelection() {
        selection = []
        runtimeSelection = []
    }

    func requestDelete() {
        guard (phase == .ready || phase == .done), hasSelection else { return }
        isConfirmationPresented = true
    }

    func cancelConfirmation() { isConfirmationPresented = false }

    func confirmDelete() async {
        guard (phase == .ready || phase == .done), isConfirmationPresented else { return }
        isConfirmationPresented = false
        let chosenDevices = selectedDevices
        let chosenRuntimes = selectedRuntimes
        let confirmedIDs = Set(chosenDevices.map(\.cleanupID) + chosenRuntimes.map(\.cleanupID))
        let confirmation = CleanupConfirmation(date: Date(), confirmedItemIDs: confirmedIDs)
        phase = .deleting

        var combinedResults: [CleanupItemResult] = []
        if !chosenDevices.isEmpty {
            let deviceReport = await service.delete(chosenDevices, confirmation: confirmation)
            combinedResults.append(contentsOf: deviceReport.results)
        }
        if !chosenRuntimes.isEmpty {
            let runtimeReport = await service.deleteRuntimes(chosenRuntimes, confirmation: confirmation)
            combinedResults.append(contentsOf: runtimeReport.results)
        }
        let report = CleanupReport(date: Date(), results: combinedResults)
        lastReport = report
        do {
            try await history.save(report)
            historyError = nil
            await onHistoryUpdated?()
        } catch {
            historyError = "Deletion finished, but it could not be saved to history."
        }
        // Refresh from simctl so the list reflects reality.
        phase = .ready
        await load()
        phase = .done
    }

    func dismissResult() { phase = .ready }
}
