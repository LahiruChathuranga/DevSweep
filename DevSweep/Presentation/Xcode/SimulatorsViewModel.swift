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
    private(set) var lastReport: CleanupReport?
    private(set) var historyError: String?
    var isConfirmationPresented = false

    private let service: any SimulatorServicing
    private let history: any CleanupHistoryStoring

    init(service: any SimulatorServicing, history: any CleanupHistoryStoring) {
        self.service = service
        self.history = history
    }

    var selectedDevices: [SimulatorDevice] { devices.filter { selection.contains($0.udid) } }
    var selectedBytes: Int64 { selectedDevices.reduce(0) { $0 + $1.bytes } }
    var unavailableDevices: [SimulatorDevice] { devices.filter { !$0.isAvailable } }
    var totalDeviceBytes: Int64 { devices.reduce(0) { $0 + $1.bytes } }
    var runtimeBytes: Int64 { runtimes.reduce(0) { $0 + $1.sizeBytes } }

    func load() async {
        guard phase != .loading, phase != .deleting else { return }
        phase = .loading
        selection = []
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

    func selectUnavailable() {
        selection = Set(unavailableDevices.filter(isSelectable).map(\.udid))
    }

    func clearSelection() { selection = [] }

    func requestDelete() {
        guard (phase == .ready || phase == .done), !selection.isEmpty else { return }
        isConfirmationPresented = true
    }

    func cancelConfirmation() { isConfirmationPresented = false }

    func confirmDelete() async {
        guard (phase == .ready || phase == .done), isConfirmationPresented else { return }
        isConfirmationPresented = false
        let chosen = selectedDevices
        let confirmation = CleanupConfirmation(date: Date(), confirmedItemIDs: Set(chosen.map(\.cleanupID)))
        phase = .deleting
        let report = await service.delete(chosen, confirmation: confirmation)
        lastReport = report
        do {
            try await history.save(report)
            historyError = nil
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
