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
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 60) {
        self.timeout = max(1, timeout)
    }

    public func run(executable: URL, arguments: [String]) async throws -> ProcessOutput {
        try Task.checkCancellation()
        let job = Job(executable: executable, arguments: arguments, timeout: timeout)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do { continuation.resume(returning: try job.run()) }
                    catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: {
            job.cancel()
        }
    }

    private final class Job: @unchecked Sendable {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        let timeout: TimeInterval
        private let lock = NSLock()
        private var cancelled = false

        init(executable: URL, arguments: [String], timeout: TimeInterval) {
            self.timeout = timeout
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
        }

        func cancel() {
            lock.withLock {
                cancelled = true
                if process.isRunning { process.terminate() }
            }
        }

        func run() throws -> ProcessOutput {
            let alreadyCancelled = lock.withLock { cancelled }
            if alreadyCancelled { throw CancellationError() }

            try process.run()

            // Timeout guard so a stalled CoreSimulator daemon cannot wedge a worker thread forever.
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler { [weak self] in
                self?.cancel()
            }
            timer.resume()
            defer { timer.cancel() }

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

            if lock.withLock({ cancelled }) {
                throw CancellationError()
            }
            return ProcessOutput(status: process.terminationStatus, stdout: outData,
                                 stderr: String(decoding: errData, as: UTF8.self))
        }
    }
}
