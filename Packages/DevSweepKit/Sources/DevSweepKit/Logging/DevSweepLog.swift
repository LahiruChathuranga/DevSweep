import os

/// Structured logging. Do not log full user paths at public privacy level.
public enum DevSweepLog {
    private static let subsystem = "com.devsweep.app"
    public static let scan = Logger(subsystem: subsystem, category: "scan")
    public static let cleanup = Logger(subsystem: subsystem, category: "cleanup")
    public static let permissions = Logger(subsystem: subsystem, category: "permissions")
    public static let licensing = Logger(subsystem: subsystem, category: "licensing")
}
