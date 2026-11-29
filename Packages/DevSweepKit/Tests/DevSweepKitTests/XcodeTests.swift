import Testing
import Foundation
import AppKit
@testable import DevSweepKit

// MARK: - Fakes and fixtures

final class FakeRunner: ProcessRunning, @unchecked Sendable {
    struct Call: Equatable { let executable: String; let arguments: [String] }
    private let lock = NSLock()
    private var _calls: [Call] = []
    var devicesJSON: String
    var runtimesJSON: String = "{}"
    var listStatus: Int32 = 0
    var deleteStatuses: [String: Int32] = [:]
    /// If set, listing returns this state for the udid on the *second* list (simulates a boot after the UI loaded).
    var stateOverrides: [String: String] = [:]

    init(devicesJSON: String) { self.devicesJSON = devicesJSON }

    var calls: [Call] { lock.withLock { _calls } }
    var deleteCalls: [Call] { calls.filter { $0.arguments.starts(with: ["simctl", "delete"]) } }

    func run(executable: URL, arguments: [String]) async throws -> ProcessOutput {
        lock.withLock { _calls.append(Call(executable: executable.path, arguments: arguments)) }
        if arguments == ["simctl", "list", "devices", "-j"] {
            var json = devicesJSON
            for (udid, state) in stateOverrides { json = json.replacingOccurrences(of: "\"state\":\"Shutdown\",\"udid\":\"\(udid)\"", with: "\"state\":\"\(state)\",\"udid\":\"\(udid)\"") }
            return ProcessOutput(status: listStatus, stdout: Data(json.utf8), stderr: listStatus == 0 ? "" : "list failed")
        }
        if arguments == ["simctl", "runtime", "list", "-j"] {
            return ProcessOutput(status: listStatus, stdout: Data(runtimesJSON.utf8), stderr: "")
        }
        if arguments.count == 3, arguments[1] == "delete" {
            let status = deleteStatuses[arguments[2]] ?? 0
            return ProcessOutput(status: status, stdout: Data(), stderr: status == 0 ? "" : "delete failed")
        }
        return ProcessOutput(status: 99, stdout: Data(), stderr: "unexpected")
    }
}

let udidA = "11111111-1111-1111-1111-111111111111"   // shutdown, available
let udidB = "22222222-2222-2222-2222-222222222222"   // booted
let udidC = "33333333-3333-3333-3333-333333333333"   // shutdown, unavailable

func devicesJSON() -> String {
    """
    {"devices":{
      "com.apple.CoreSimulator.SimRuntime.iOS-26-0":[
        {"state":"Shutdown","udid":"\(udidA)","name":"iPhone 17 Pro","isAvailable":true,"lastUsedAt":"2026-11-25T15:48:35Z"},
        {"state":"Booted","udid":"\(udidB)","name":"iPhone Duo","isAvailable":true}
      ],
      "com.apple.CoreSimulator.SimRuntime.iOS-18-0":[
        {"state":"Shutdown","udid":"\(udidC)","name":"iPhone 15","isAvailable":false}
      ]
    }}
    """
}

let runtimesFixture = """
{"AAA":{"build":"23A8464","deletable":true,"identifier":"AAA","lastUsedAt":"2026-11-25T16:34:03Z","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-26-0","sizeBytes":8000,"state":"Ready","version":"26.0.1"},
 "BBB":{"build":"24A1","identifier":"BBB","sizeBytes":9000,"version":"27.0"}}
"""

private func makeSimSandbox(_ box: TestSandbox) throws {
    for (udid, size) in [(udidA, 100_000), (udidB, 50_000), (udidC, 20_000)] {
        try box.write("Library/Developer/CoreSimulator/Devices/\(udid)/data/blob", bytes: size)
    }
}

private func service(_ runner: FakeRunner, _ box: TestSandbox) -> SimulatorService {
    SimulatorService(runner: runner, homeDirectory: box.home, now: { Date(timeIntervalSince1970: 42) })
}

// MARK: - ProcessRunner

@Suite("ProcessRunner")
struct ProcessRunnerTests {
    @Test func capturesStdoutAndStatus() async throws {
        let out = try await ProcessRunner().run(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["hello"])
        #expect(out.status == 0)
        #expect(String(decoding: out.stdout, as: UTF8.self) == "hello\n")
        #expect(out.stderr.isEmpty)
    }

    @Test func reportsNonZeroStatus() async throws {
        let out = try await ProcessRunner().run(executable: URL(fileURLWithPath: "/usr/bin/false"), arguments: [])
        #expect(out.status == 1)
    }

    @Test func capturesStderr() async throws {
        let out = try await ProcessRunner().run(executable: URL(fileURLWithPath: "/bin/ls"),
                                                arguments: ["/definitely/not/here"])
        #expect(out.status != 0)
        #expect(!out.stderr.isEmpty)
    }

    @Test func missingExecutableThrows() async {
        await #expect(throws: (any Error).self) {
            try await ProcessRunner().run(executable: URL(fileURLWithPath: "/no/such/binary"), arguments: [])
        }
    }

    @Test func handlesOutputLargerThanPipeBuffer() async throws {
        // ~1.3 MB, far above the 64 KB pipe buffer: would deadlock if output were not drained.
        let out = try await ProcessRunner().run(executable: URL(fileURLWithPath: "/usr/bin/seq"),
                                                arguments: ["1", "200000"])
        #expect(out.status == 0)
        #expect(out.stdout.count > 1_000_000)
    }

    @Test func argumentsAreNotInterpretedByAShell() async throws {
        let out = try await ProcessRunner().run(executable: URL(fileURLWithPath: "/bin/echo"),
                                                arguments: ["$HOME; rm -rf /"])
        #expect(String(decoding: out.stdout, as: UTF8.self) == "$HOME; rm -rf /\n")
    }
}

// MARK: - SimctlCommand and names

@Suite("SimctlCommand and RuntimeName")
struct SimctlCommandTests {
    @Test func argumentsAreFixed() {
        #expect(SimctlCommand.listDevices.arguments == ["simctl", "list", "devices", "-j"])
        #expect(SimctlCommand.listRuntimes.arguments == ["simctl", "runtime", "list", "-j"])
        #expect(SimctlCommand.deleteDevice(udid: udidA).arguments == ["simctl", "delete", udidA])
        #expect(SimctlCommand.executable.path == "/usr/bin/xcrun")
    }

    @Test func deleteAcceptsOnlyValidUUIDs() throws {
        #expect(try SimctlCommand.delete(udid: udidA) == .deleteDevice(udid: udidA))
        for bad in ["all", "unavailable", "", "--help", "\(udidA); ls", "../x"] {
            #expect(throws: SafetyViolation.invalidIdentifier) { try SimctlCommand.delete(udid: bad) }
        }
    }

    @Test func runtimeDisplayNames() {
        #expect(RuntimeName.display("com.apple.CoreSimulator.SimRuntime.iOS-26-0") == "iOS 26.0")
        #expect(RuntimeName.display("com.apple.CoreSimulator.SimRuntime.watchOS-11-2") == "watchOS 11.2")
        #expect(RuntimeName.display("com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4") == "iOS 27.2 (iPhone19-4)")
        #expect(RuntimeName.display("garbage") == "")
        #expect(RuntimeName.display("com.apple.CoreSimulator.SimRuntime.visionOS") == "visionOS")
    }
}

// MARK: - SimulatorService

@Suite("SimulatorService")
struct SimulatorServiceTests {
    @Test func listsDevicesWithSizesStatesAndOrdering() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let devices = try await service(runner, box).listDevices()

        #expect(devices.count == 3)
        #expect(devices.first?.udid == udidC)                 // unavailable first
        #expect(devices[1].udid == udidA)                     // then largest
        let a = try #require(devices.first { $0.udid == udidA })
        #expect(a.name == "iPhone 17 Pro")
        #expect(a.runtimeName == "iOS 26.0")
        #expect(a.bytes >= 100_000)
        #expect(a.isAvailable && !a.isInUse)
        #expect(a.lastUsedAt == ISO8601DateFormatter().date(from: "2026-11-25T15:48:35Z"))
        #expect(a.directory.path.hasSuffix("CoreSimulator/Devices/\(udidA)"))
        let b = try #require(devices.first { $0.udid == udidB })
        #expect(b.isInUse)
        #expect(b.lastUsedAt == nil)
        #expect(devices.first { $0.udid == udidC }?.isAvailable == false)
        #expect(runner.calls.first == .init(executable: "/usr/bin/xcrun", arguments: ["simctl", "list", "devices", "-j"]))
    }

    @Test func missingDeviceFolderGivesZeroBytes() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let devices = try await service(FakeRunner(devicesJSON: devicesJSON()), box).listDevices()
        #expect(devices.allSatisfy { $0.bytes == 0 })
    }

    @Test func listFailureThrowsCommandFailed() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON()); runner.listStatus = 1
        await #expect(throws: SimulatorError.commandFailed("list failed")) {
            try await service(runner, box).listDevices()
        }
    }

    @Test func garbageOutputThrowsUnreadable() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        await #expect(throws: SimulatorError.unreadableOutput) {
            try await service(FakeRunner(devicesJSON: "not json"), box).listDevices()
        }
    }

    @Test func parsesRuntimes() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON()); runner.runtimesJSON = runtimesFixture
        let runtimes = try await service(runner, box).listRuntimes()
        #expect(runtimes.map(\.identifier) == ["BBB", "AAA"])      // largest first
        let a = try #require(runtimes.first { $0.identifier == "AAA" })
        #expect(a.displayName == "iOS 26.0")
        #expect(a.version == "26.0.1" && a.build == "23A8464" && a.sizeBytes == 8000 && a.deletable)
        #expect(a.lastUsedAt != nil)
        let b = try #require(runtimes.first { $0.identifier == "BBB" })
        #expect(b.displayName == "Runtime 24A1")                  // no runtimeIdentifier
        #expect(!b.deletable)
    }

    @Test func runtimeGarbageThrows() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON()); runner.runtimesJSON = "[1,2]"
        await #expect(throws: SimulatorError.unreadableOutput) { try await service(runner, box).listRuntimes() }
    }

    @Test func deletesOnlyConfirmedShutdownDevices() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let devices = try await svc.listDevices()
        let a = try #require(devices.first { $0.udid == udidA })
        let c = try #require(devices.first { $0.udid == udidC })
        let confirmation = CleanupConfirmation(date: Date(), confirmedItemIDs: [a.cleanupID, c.cleanupID])

        let report = await svc.delete([a, c], confirmation: confirmation)
        #expect(report.removedCount == 2)
        #expect(report.permanentlyDeletedItems.count == 2)
        #expect(report.trashedCount == 0)
        #expect(report.bytesRecovered == a.bytes + c.bytes)
        #expect(report.date == Date(timeIntervalSince1970: 42))
        #expect(Set(runner.deleteCalls.map(\.arguments)) == [["simctl", "delete", udidA], ["simctl", "delete", udidC]])
        #expect(runner.deleteCalls.allSatisfy { $0.executable == "/usr/bin/xcrun" })
    }

    @Test func neverDeletesBootedDevicesEvenIfConfirmed() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let b = try #require(try await svc.listDevices().first { $0.udid == udidB })
        let report = await svc.delete([b], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [b.cleanupID]))
        #expect(report.results.first?.outcome == .rejected(.deviceInUse))
        #expect(runner.deleteCalls.isEmpty)
    }

    @Test func rechecksStateRightBeforeDeleting() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let a = try #require(try await svc.listDevices().first { $0.udid == udidA })
        runner.stateOverrides[udidA] = "Booted"      // booted after the list was shown
        let report = await svc.delete([a], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [a.cleanupID]))
        #expect(report.results.first?.outcome == .rejected(.deviceInUse))
        #expect(runner.deleteCalls.isEmpty)
    }

    @Test func rejectsUnconfirmedAndNilConfirmation() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let a = try #require(try await svc.listDevices().first { $0.udid == udidA })
        let none = await svc.delete([a], confirmation: nil)
        let other = await svc.delete([a], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: ["/other"]))
        #expect(none.results.first?.outcome == .rejected(.notConfirmed))
        #expect(other.results.first?.outcome == .rejected(.notConfirmed))
        #expect(runner.deleteCalls.isEmpty)
    }

    @Test func rejectsDeviceThatNoLongerExists() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let ghostUDID = "99999999-9999-9999-9999-999999999999"
        let ghost = SimulatorDevice(udid: ghostUDID, name: "Ghost", runtimeIdentifier: "x", state: "Shutdown",
                                    isAvailable: true, lastUsedAt: nil,
                                    directory: box.home.appendingPathComponent("g"), bytes: 1)
        let report = await svc.delete([ghost], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [ghost.cleanupID]))
        #expect(report.results.first?.outcome == .rejected(.notFound))
    }

    @Test func rejectsMalformedUDIDs() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let bad = SimulatorDevice(udid: "unavailable", name: "x", runtimeIdentifier: "x", state: "Shutdown",
                                  isAvailable: true, lastUsedAt: nil, directory: box.home.appendingPathComponent("b"), bytes: 1)
        let report = await service(runner, box).delete([bad], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [bad.cleanupID]))
        #expect(report.results.first?.outcome == .rejected(.invalidIdentifier))
        #expect(runner.deleteCalls.isEmpty)
    }

    @Test func reportsSimctlFailureAndContinues() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        try makeSimSandbox(box)
        let runner = FakeRunner(devicesJSON: devicesJSON())
        runner.deleteStatuses[udidA] = 1
        let svc = service(runner, box)
        let devices = try await svc.listDevices()
        let a = try #require(devices.first { $0.udid == udidA })
        let c = try #require(devices.first { $0.udid == udidC })
        let report = await svc.delete([a, c], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [a.cleanupID, c.cleanupID]))
        #expect(report.failedCount == 1)
        #expect(report.removedCount == 1)
        #expect(report.results.first { $0.item.id == a.cleanupID }?.outcome == .failed("delete failed"))
    }

    @Test func failsSafelyWhenStateCannotBeVerified() async throws {
        let box = try TestSandbox(); defer { box.remove() }
        let runner = FakeRunner(devicesJSON: devicesJSON())
        let svc = service(runner, box)
        let a = SimulatorDevice(udid: udidA, name: "x", runtimeIdentifier: "x", state: "Shutdown", isAvailable: true,
                                lastUsedAt: nil, directory: box.home.appendingPathComponent("a"), bytes: 1)
        runner.listStatus = 1
        let report = await svc.delete([a], confirmation: CleanupConfirmation(date: Date(), confirmedItemIDs: [a.cleanupID]))
        #expect(report.results.first?.outcome == .failed("Could not verify simulator state."))
        #expect(runner.deleteCalls.isEmpty)
    }

    @Test func parseDateHandlesNilAndBadInput() {
        #expect(SimulatorService.parseDate(nil) == nil)
        #expect(SimulatorService.parseDate("yesterday") == nil)
        #expect(SimulatorService.parseDate("2026-01-01T00:00:00Z") != nil)
    }

    @Test func deviceDerivedProperties() {
        let device = SimulatorDevice(udid: udidA, name: "n", runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-18-0",
                                     state: "Booting", isAvailable: true, lastUsedAt: nil,
                                     directory: URL(fileURLWithPath: "/tmp/d"), bytes: 1)
        #expect(device.isInUse)
        #expect(device.id == udidA)
        #expect(device.cleanupID == "/tmp/d")
        #expect(device.runtimeName == "iOS 18.0")
    }
}

// MARK: - Xcode support: warnings, report, history

@Suite("Xcode support")
struct XcodeSupportTests {
    private func item(_ id: String) -> CleanupItem {
        TestSandbox.item(URL(fileURLWithPath: "/tmp/\(id)"), location: id)
    }

    @Test func derivedDataWarnsOnlyWhenXcodeRuns() {
        #expect(CleanupWarnings.warnings(for: [item("xcode.derivedData")], xcodeRunning: false).isEmpty)
        #expect(CleanupWarnings.warnings(for: [item("xcode.derivedData")], xcodeRunning: true).count == 1)
    }

    @Test func archivesAlwaysWarn() {
        #expect(CleanupWarnings.warnings(for: [item("xcode.archives")], xcodeRunning: false).count == 1)
    }

    @Test func deviceSupportWarns() {
        #expect(CleanupWarnings.warnings(for: [item("xcode.deviceSupport")], xcodeRunning: false).count == 1)
        #expect(CleanupWarnings.warnings(for: [item("xcode.watchDeviceSupport")], xcodeRunning: false).count == 1)
    }

    @Test func unrelatedItemsAndEmptyHaveNoWarnings() {
        #expect(CleanupWarnings.warnings(for: [item("node.npm")], xcodeRunning: true).isEmpty)
        #expect(CleanupWarnings.warnings(for: [], xcodeRunning: true).isEmpty)
    }

    @Test func warningsCombine() {
        let all = CleanupWarnings.warnings(for: [item("xcode.derivedData"), item("xcode.archives"), item("xcode.deviceSupport")],
                                           xcodeRunning: true)
        #expect(all.count == 3)
    }

    @Test func realMonitorMatchesWorkspace() {
        let expected = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.dt.Xcode" }
        #expect(NSWorkspaceXcodeMonitor().isXcodeRunning == expected)
        #expect(NSWorkspaceXcodeMonitor.bundleIdentifier == "com.apple.dt.Xcode")
    }

    @Test func deletedOutcomeCountsAsRecoveredButNotTrashed() {
        let a = TestSandbox.item(URL(fileURLWithPath: "/tmp/a"), bytes: 10)
        let b = TestSandbox.item(URL(fileURLWithPath: "/tmp/b"), bytes: 5)
        let report = CleanupReport(date: Date(), results: [CleanupItemResult(item: a, outcome: .deleted),
                                                           CleanupItemResult(item: b, outcome: .trashed)])
        #expect(report.trashedCount == 1)
        #expect(report.removedCount == 2)
        #expect(report.bytesRecovered == 15)
        #expect(report.permanentlyDeletedItems == [a])
        #expect(report.removedItems == [b, a])
    }

    @Test func historyRecordsPermanentDeletions() async throws {
        let store = try SwiftDataCleanupHistoryStore.make(inMemory: true)
        let a = TestSandbox.item(URL(fileURLWithPath: "/tmp/a"), name: "Simulator", bytes: 10)
        let saved = try await store.save(CleanupReport(date: Date(), results: [CleanupItemResult(item: a, outcome: .deleted)]))
        #expect(saved?.itemCount == 1)
        #expect(saved?.bytesRecovered == 10)
        #expect(saved?.categoryNames == ["Simulator"])
    }
}
