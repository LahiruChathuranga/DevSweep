import Foundation

public struct ProcessOutput: Sendable, Equatable {
    public let status: Int32
    public let stdout: Data
    public let stderr: String

    public init(status: Int32, stdout: Data, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol ProcessRunning: Sendable {
    /// Runs an executable directly with an argument vector. No shell is involved.
    func run(executable: URL, arguments: [String]) async throws -> ProcessOutput
}

public struct ProcessRunner: ProcessRunning {
    public init() {}

    public func run(executable: URL, arguments: [String]) async throws -> ProcessOutput {
        let job = Job(executable: executable, arguments: arguments)
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do { continuation.resume(returning: try job.run()) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    private final class Job: @unchecked Sendable {
        let process = Process()
        let out = Pipe()
        let err = Pipe()

        init(executable: URL, arguments: [String]) {
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
        }

        func run() throws -> ProcessOutput {
            try process.run()
            // Drain stderr concurrently so neither pipe can fill and block the child.
            nonisolated(unsafe) var errData = Data()
            let group = DispatchGroup()
            group.enter()
            let errHandle = err.fileHandleForReading
            DispatchQueue.global().async {
                errData = errHandle.readDataToEndOfFile()
                group.leave()
            }
            let outData = out.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            process.waitUntilExit()
            return ProcessOutput(status: process.terminationStatus, stdout: outData,
                                 stderr: String(decoding: errData, as: UTF8.self))
        }
    }
}
