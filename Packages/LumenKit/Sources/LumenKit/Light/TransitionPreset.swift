/// The transition times a person can choose for brightness, color temperature and color
/// changes.
public enum TransitionPreset: Double, CaseIterable, Sendable {
    case instant = 0
    case fast = 0.4
    case smooth = 1
    case verySmooth = 2.5

    /// The transition until the person chooses one.
    public static let standard = TransitionPreset.fast

    /// The transition time in seconds.
    public var seconds: Double { rawValue }
}
