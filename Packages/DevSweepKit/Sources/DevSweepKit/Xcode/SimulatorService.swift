import Foundation

public struct SimulatorDevice: Sendable, Identifiable, Equatable {
    public var id: String { udid }
    public let udid: String
    public let name: String
    public let runtimeIdentifier: String
    public let state: String
    public let isAvailable: Bool
    public let lastUsedAt: Date?
    public let directory: URL
    public let bytes: Int64

    public init(udid: String, name: String, runtimeIdentifier: String, state: String, isAvailable: Bool,
                lastUsedAt: Date?, directory: URL, bytes: Int64) {
        self.udid = udid
        self.name = name
        self.runtimeIdentifier = runtimeIdentifier
        self.state = state
        self.isAvailable = isAvailable
        self.lastUsedAt = lastUsedAt
        self.directory = directory
        self.bytes = bytes
    }

    /// Identifier used in `CleanupConfirmation` (the device folder path, like `CleanupItem.id`).
    public var cleanupID: String { directory.path }

    /// Anything other than a fully shut-down device is treated as in use.
    public var isInUse: Bool { state != "Shutdown" }
    public var runtimeName: String { RuntimeName.display(runtimeIdentifier) }
}

/// Installed simulator runtime (deletable runtimes can be removed via `simctl runtime delete`).
public struct SimulatorRuntime: Sendable, Identifiable, Equatable {
    public var id: String { identifier }
    public let identifier: String
    public let runtimeIdentifier: String
    public let version: String
    public let build: String
    public let sizeBytes: Int64
    public let deletable: Bool
    public let lastUsedAt: Date?

    public init(identifier: String, runtimeIdentifier: String, version: String, build: String,
                sizeBytes: Int64, deletable: Bool, lastUsedAt: Date?) {
        self.identifier = identifier
        self.runtimeIdentifier = runtimeIdentifier
        self.version = version
        self.build = build
        self.sizeBytes = sizeBytes
        self.deletable = deletable
        self.lastUsedAt = lastUsedAt
    }

    public var cleanupID: String { "runtime:\(identifier)" }

    public var displayName: String {
        let base = RuntimeName.display(runtimeIdentifier)
        return base.isEmpty ? "Runtime \(build)" : base
    }
}

public enum RuntimeName {
    /// "com.apple.CoreSimulator.SimRuntime.iOS-26-0" -> "iOS 26.0"
    public static func display(_ identifier: String) -> String {
        guard let range = identifier.range(of: "SimRuntime.") else { return "" }
        let parts = identifier[range.upperBound...].split(separator: "-").map(String.init)
        guard let platform = parts.first else { return "" }
        let numeric = parts.dropFirst().prefix { Int($0) != nil }
        let rest = parts.dropFirst().dropFirst(numeric.count)
        var text = platform
        if !numeric.isEmpty { text += " " + numeric.joined(separator: ".") }
        if !rest.isEmpty { text += " (" + rest.joined(separator: "-") + ")" }
        return text
    }
}

/// The only simctl invocations DevSweep can build. No free-form arguments.
public enum SimctlCommand: Equatable, Sendable {
    case listDevices
    case listRuntimes
    case deleteDevice(udid: String)
    case removeRuntime(identifier: String)

    public static let executable = URL(fileURLWithPath: "/usr/bin/xcrun")

    /// Builds a delete command, rejecting anything that is not a valid UUID.
    public static func delete(udid: String) throws -> SimctlCommand {
        guard UUID(uuidString: udid) != nil else { throw SafetyViolation.invalidIdentifier }
        return .deleteDevice(udid: udid)
    }

    /// Builds a runtime delete command, rejecting anything that is not a valid UUID.
    public static func deleteRuntime(identifier: String) throws -> SimctlCommand {
        guard UUID(uuidString: identifier) != nil else { throw SafetyViolation.invalidIdentifier }
        return .removeRuntime(identifier: identifier)
    }

    public var arguments: [String] {
        switch self {
        case .listDevices: ["simctl", "list", "devices", "-j"]
        case .listRuntimes: ["simctl", "runtime", "list", "-j"]
        case .deleteDevice(let udid): ["simctl", "delete", udid]
        case .removeRuntime(let identifier): ["simctl", "runtime", "delete", identifier]
        }
    }
}

public enum SimulatorError: Error, Equatable {
    case commandFailed(String)
    case unreadableOutput
}

public protocol SimulatorServicing: Sendable {
    func listDevices() async throws -> [SimulatorDevice]
    func listRuntimes() async throws -> [SimulatorRuntime]
    /// Permanently deletes the confirmed, shut-down devices through `simctl delete`.
    /// This is not recoverable from the Trash.
    func delete(_ devices: [SimulatorDevice], confirmation: CleanupConfirmation?) async -> CleanupReport
    /// Permanently deletes the confirmed, deletable runtimes through `simctl runtime delete`.
    func deleteRuntimes(_ runtimes: [SimulatorRuntime], confirmation: CleanupConfirmation?) async -> CleanupReport
}

public struct SimulatorService: SimulatorServicing {
    private let runner: any ProcessRunning
    private let fileSystem: FileSystemService
    private let homeDirectory: URL
    private let now: @Sendable () -> Date

    public init(runner: any ProcessRunning = ProcessRunner(),
                fileSystem: FileSystemService = LocalFileSystemService(),
                homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.runner = runner
        self.fileSystem = fileSystem
        self.homeDirectory = homeDirectory
        self.now = now
    }

    // MARK: Parsing

    private struct RawDevices: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
            let lastUsedAt: String?
        }
        let devices: [String: [Device]]
    }

    private struct RawRuntime: Decodable {
        let identifier: String?
        let runtimeIdentifier: String?
        let version: String?
        let build: String?
        let sizeBytes: Int64?
        let deletable: Bool?
        let lastUsedAt: String?
    }

    static func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }

    static func parseDevices(_ data: Data) throws -> [(device: RawDeviceInfo, runtime: String)] {
        guard let raw = try? JSONDecoder().decode(RawDevices.self, from: data) else {
            throw SimulatorError.unreadableOutput
        }
        return raw.devices.flatMap { runtime, devices in
            devices.map { (RawDeviceInfo(udid: $0.udid, name: $0.name, state: $0.state,
                                         isAvailable: $0.isAvailable ?? true,
                                         lastUsedAt: parseDate($0.lastUsedAt)), runtime) }
        }
    }

    struct RawDeviceInfo: Sendable {
        let udid: String, name: String, state: String, isAvailable: Bool, lastUsedAt: Date?
    }

    static func parseRuntimes(_ data: Data) throws -> [SimulatorRuntime] {
        guard let raw = try? JSONDecoder().decode([String: RawRuntime].self, from: data) else {
            throw SimulatorError.unreadableOutput
        }
        return raw.map { key, value in
            SimulatorRuntime(identifier: value.identifier ?? key,
                             runtimeIdentifier: value.runtimeIdentifier ?? "",
                             version: value.version ?? "", build: value.build ?? "",
                             sizeBytes: value.sizeBytes ?? 0, deletable: value.deletable ?? false,
                             lastUsedAt: parseDate(value.lastUsedAt))
        }.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    private func run(_ command: SimctlCommand) async throws -> ProcessOutput {
        let output = try await runner.run(executable: SimctlCommand.executable, arguments: command.arguments)
        guard output.status == 0 else {
            throw SimulatorError.commandFailed(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    private func directory(for udid: String) -> URL {
        homeDirectory.appendingPathComponent("Library/Developer/CoreSimulator/Devices/\(udid)")
    }

    // MARK: Listing

    public func listDevices() async throws -> [SimulatorDevice] {
        let parsed = try Self.parseDevices(try await run(.listDevices).stdout)
        let fileSystem = fileSystem
        var devices: [SimulatorDevice] = []
        await withTaskGroup(of: SimulatorDevice.self) { group in
            var iterator = parsed.makeIterator()
            func addNext(_ group: inout TaskGroup<SimulatorDevice>) -> Bool {
                guard let entry = iterator.next() else { return false }
                let dir = directory(for: entry.device.udid)
                group.addTask {
                    let size = fileSystem.itemExists(at: dir)
                        ? (try? await fileSystem.allocatedSize(of: dir))?.bytes ?? 0 : 0
                    return SimulatorDevice(udid: entry.device.udid, name: entry.device.name,
                                           runtimeIdentifier: entry.runtime, state: entry.device.state,
                                           isAvailable: entry.device.isAvailable,
                                           lastUsedAt: entry.device.lastUsedAt, directory: dir, bytes: size)
                }
                return true
            }
            var running = 0
            while running < 4, addNext(&group) { running += 1 }
            while let device = await group.next() {
                devices.append(device)
                _ = addNext(&group)
            }
        }
        // Unavailable first (clearly stale), then largest.
        return devices.sorted {
            if $0.isAvailable != $1.isAvailable { return !$0.isAvailable }
            return $0.bytes > $1.bytes
        }
    }

    public func listRuntimes() async throws -> [SimulatorRuntime] {
        try Self.parseRuntimes(try await run(.listRuntimes).stdout)
    }

    // MARK: Deletion

    public func delete(_ devices: [SimulatorDevice], confirmation: CleanupConfirmation?) async -> CleanupReport {
        let confirmed = confirmation?.confirmedItemIDs ?? []
        // Fresh state: a device may have been booted since the list was shown.
        let current = try? await listDevicesWithoutSizes()
        var results: [CleanupItemResult] = []

        for device in devices {
            let item = CleanupItem(url: device.directory, locationID: "sim.coreSimulator",
                                   locationName: "Simulator", category: .simulators,
                                   bytes: device.bytes, fileCount: 0, modificationDate: device.lastUsedAt)
            results.append(CleanupItemResult(item: item, outcome: await deleteOne(device, confirmed: confirmed, current: current)))
        }
        let report = CleanupReport(date: now(), results: results)
        DevSweepLog.cleanup.info("Simulator cleanup: \(report.removedCount) deleted, \(report.rejectedCount) rejected, \(report.failedCount) failed")
        return report
    }

    public func deleteRuntimes(_ runtimes: [SimulatorRuntime], confirmation: CleanupConfirmation?) async -> CleanupReport {
        let confirmed = confirmation?.confirmedItemIDs ?? []
        let current = try? await listRuntimes()
        let currentByID = current.map { Dictionary($0.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first }) }
        var results: [CleanupItemResult] = []

        for runtime in runtimes {
            let item = CleanupItem(url: URL(fileURLWithPath: "/Library/Developer/CoreSimulator/Images/\(runtime.identifier)"),
                                   locationID: "sim.runtime",
                                   locationName: "Simulator Runtime",
                                   category: .simulators,
                                   bytes: runtime.sizeBytes,
                                   fileCount: 0,
                                   modificationDate: runtime.lastUsedAt)
            results.append(CleanupItemResult(item: item, outcome: await deleteOneRuntime(runtime, confirmed: confirmed, current: currentByID)))
        }
        let report = CleanupReport(date: now(), results: results)
        DevSweepLog.cleanup.info("Simulator runtime cleanup: \(report.removedCount) deleted, \(report.rejectedCount) rejected, \(report.failedCount) failed")
        return report
    }

    private func deleteOneRuntime(_ runtime: SimulatorRuntime, confirmed: Set<String>,
                                  current: [String: SimulatorRuntime]?) async -> CleanupOutcome {
        guard confirmed.contains(runtime.cleanupID) else { return .rejected(.notConfirmed) }
        guard let command = try? SimctlCommand.deleteRuntime(identifier: runtime.identifier) else {
            return .rejected(.invalidIdentifier)
        }
        guard let current else { return .failed("Could not verify runtime state.") }
        guard let live = current[runtime.identifier] else { return .rejected(.notFound) }
        guard live.deletable else { return .rejected(.locationNotAllowed) }
        do {
            _ = try await run(command)
            return .deleted
        } catch SimulatorError.commandFailed(let message) {
            return .failed(message.isEmpty ? "simctl runtime delete failed" : message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func listDevicesWithoutSizes() async throws -> [String: String] {
        let parsed = try Self.parseDevices(try await run(.listDevices).stdout)
        return Dictionary(parsed.map { ($0.device.udid, $0.device.state) }, uniquingKeysWith: { first, _ in first })
    }

    private func deleteOne(_ device: SimulatorDevice, confirmed: Set<String>,
                           current: [String: String]?) async -> CleanupOutcome {
        guard confirmed.contains(device.cleanupID) else { return .rejected(.notConfirmed) }
        guard let command = try? SimctlCommand.delete(udid: device.udid) else {
            return .rejected(.invalidIdentifier)
        }
        guard let current else { return .failed("Could not verify simulator state.") }
        guard let state = current[device.udid] else { return .rejected(.notFound) }
        guard state == "Shutdown" else { return .rejected(.deviceInUse) }
        do {
            _ = try await run(command)
            return .deleted
        } catch SimulatorError.commandFailed(let message) {
            return .failed(message.isEmpty ? "simctl failed" : message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
