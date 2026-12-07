import Foundation

public protocol AppPreferencesStoring: Sendable {
    var hasCompletedOnboarding: Bool { get set }
    var defaultLargeFileMinimumBytes: Int64 { get set }
    func resetOnboarding()
}

public final class UserDefaultsAppPreferencesStore: AppPreferencesStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let onboardingKey: String
    private let largeFileMinKey: String

    public static let defaultLargeFileMinimum: Int64 = 100_000_000

    public init(defaults: UserDefaults = .standard,
                onboardingKey: String = "devsweep.hasCompletedOnboarding",
                largeFileMinKey: String = "devsweep.largeFileMinimumBytes") {
        self.defaults = defaults
        self.onboardingKey = onboardingKey
        self.largeFileMinKey = largeFileMinKey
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

    public func resetOnboarding() {
        defaults.set(false, forKey: onboardingKey)
    }
}
