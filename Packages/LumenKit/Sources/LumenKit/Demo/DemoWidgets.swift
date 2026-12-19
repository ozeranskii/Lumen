import Foundation

/// The sample lights in widgets and controls, while Lumen shows its sample lights.
///
/// While active, widgets and controls read their lights from a store of the demo's own,
/// and their actions change that store instead of sending commands; see
/// ``LightSnapshotStore/current``. The person's snapshots stay where they are, untouched.
///
/// The demo ends when Lumen's sample lights quit, or at the latest when it expires, so a
/// crash can't leave widgets showing made-up lights. While the sample lights stay open,
/// ``keepActive(renewingEvery:)`` keeps extending it.
public struct DemoWidgets: Sendable {
    /// How long the demo lasts after it begins.
    public static let duration: TimeInterval = 60 * 60

    /// How often ``keepActive(renewingEvery:)`` extends the demo: well within
    /// ``duration``, so the demo never lapses while Lumen runs.
    public static let renewalInterval: Duration = .seconds(duration / 4)

    private static let expiryKey = "demoWidgetsExpiry"
    private static let snapshotsKey = "demoLightSnapshots"
    private let suiteName: String?

    /// Creates the demo in the App Group's user defaults.
    public init() {
        self.init(suiteName: SharedContainer.groupIdentifier)
    }

    init(suiteName: String?) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    /// When the demo ends, or `nil` if it isn't active.
    public func expiry(now: Date = .now) -> Date? {
        guard let expiry = defaults.object(forKey: Self.expiryKey) as? Date, expiry > now else { return nil }
        return expiry
    }

    /// The demo's store while the demo is active.
    public func activeStore(now: Date = .now) -> LightSnapshotStore? {
        expiry(now: now) == nil ? nil : store
    }

    /// Begins the demo, or extends it, and returns its store.
    @discardableResult
    public func begin(now: Date = .now) -> LightSnapshotStore {
        defaults.set(now.addingTimeInterval(Self.duration), forKey: Self.expiryKey)
        return store
    }

    /// Begins the demo and extends it every `interval` until the task is cancelled.
    ///
    /// The demo then lasts as long as Lumen shows its sample lights, and still ends within
    /// ``duration`` if Lumen doesn't quit properly.
    public func keepActive(renewingEvery interval: Duration = renewalInterval) async {
        while !Task.isCancelled {
            begin()
            try? await Task.sleep(for: interval)
        }
    }

    /// Ends the demo and removes its lights; returns `false` if it wasn't stored.
    @discardableResult
    public func end() -> Bool {
        let wasStored = defaults.object(forKey: Self.expiryKey) != nil
        defaults.removeObject(forKey: Self.expiryKey)
        store.removeAll()
        return wasStored
    }

    private var store: LightSnapshotStore {
        LightSnapshotStore(suiteName: suiteName, key: Self.snapshotsKey)
    }
}
