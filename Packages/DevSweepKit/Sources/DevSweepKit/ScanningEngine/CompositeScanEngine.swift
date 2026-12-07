import Foundation

/// Runs several scan engines and merges their batches.
public struct CompositeScanEngine: ScanEngine {
    private let engines: [any ScanEngine]

    public init(_ engines: [any ScanEngine]) { self.engines = engines }

    public var scannableCount: Int { engines.reduce(0) { $0 + $1.scannableCount } }

    public func scan() -> AsyncStream<ScanBatch> {
        let engines = engines
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: Void.self) { group in
                    for engine in engines {
                        group.addTask { for await batch in engine.scan() { continuation.yield(batch) } }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
