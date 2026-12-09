import Foundation

public protocol AppPreferencesStoring: Sendable {
    var hasCompletedOnboarding: Bool { get set }
    var defaultLargeFileMinimumBytes: Int64 { get set }
    var showMenuBarExtra: Bool { get set }
    var lowDiskWarningGB: Int { get set }
    func resetOnboarding()
}

public final class UserDefaultsAppPreferencesStore: AppPreferencesStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let onboardingKey: String
    private let largeFileMinKey: String
    private let menuBarKey: String
    private let lowDiskGBKey: String

    public static let defaultLargeFileMinimum: Int64 = 100_000_000
    public static let defaultLowDiskWarningGB: Int = 25

    public init(defaults: UserDefaults = .standard,
                onboardingKey: String = "devsweep.hasCompletedOnboarding",
                largeFileMinKey: String = "devsweep.largeFileMinimumBytes",
                menuBarKey: String = "devsweep.showMenuBarExtra",
                lowDiskGBKey: String = "devsweep.lowDiskWarningGB") {
        self.defaults = defaults
        self.onboardingKey = onboardingKey
        self.largeFileMinKey = largeFileMinKey
        self.menuBarKey = menuBarKey
        self.lowDiskGBKey = lowDiskGBKey
    }

    public var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: onboardingKey) }
        set { defaults.set(newValue, forKey: onboardingKey) }
    }

    public var defaultLargeFileMinimumBytes: Int64 {
        get {
            let stored = defaults.object(forKey: largeFileMinKey) as? Int64
                ?? (defaults.object(forKey: largeFileMinKey) as? NSNumber)?.int64Value
            return (stored ?? 0) > 0 ? stored! : Self.defaultLargeFileMinimum
        }
        set {
            defaults.set(max(1, newValue), forKey: largeFileMinKey)
        }
    }

    public var showMenuBarExtra: Bool {
        get {
            if defaults.object(forKey: menuBarKey) == nil { return true }
            return defaults.bool(forKey: menuBarKey)
        }
        set { defaults.set(newValue, forKey: menuBarKey) }
    }

    public var lowDiskWarningGB: Int {
        get {
            let stored = defaults.integer(forKey: lowDiskGBKey)
            return stored > 0 ? stored : Self.defaultLowDiskWarningGB
        }
        set { defaults.set(max(5, newValue), forKey: lowDiskGBKey) }
    }

    public func resetOnboarding() {
        defaults.set(false, forKey: onboardingKey)
    }
}
