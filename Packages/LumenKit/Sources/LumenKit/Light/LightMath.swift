import Foundation
import Matter

/// Conversions between the units people use and the units Matter uses.
public enum LightMath {
    /// The Level Control cluster's level range when a device doesn't report `MinLevel` and
    /// `MaxLevel`: their defaults in the Matter Application Cluster specification, 1…254
    /// with the Lighting feature and 0…254 without it.
    public static func defaultLevelRange(lighting: Bool) -> ClosedRange<UInt8> {
        (lighting ? 1 : 0)...254
    }

    /// A typical tunable-white range of about 2700–6500 K, in mireds.
    ///
    /// Used until a light reports its own `ColorTempPhysicalMinMireds` and
    /// `ColorTempPhysicalMaxMireds`.
    public static let defaultMiredsRange: ClosedRange<UInt16> = 153...370

    /// Returns the levels that keep a light on: every level in the range above its minimum.
    ///
    /// `MoveToLevelWithOnOff` turns a light off when it reaches `MinLevel`, so a dimmed
    /// light stops one step above it.
    public static func onLevels(in range: ClosedRange<UInt8>) -> ClosedRange<UInt8> {
        guard range.lowerBound < range.upperBound else { return range }
        return (range.lowerBound + 1)...range.upperBound
    }

    /// Returns the level for a brightness from 0 to 1, as a fraction of the range's
    /// maximum, clamped to the levels that keep the light on.
    public static func level(fromFraction fraction: Double, in range: ClosedRange<UInt8>) -> UInt8 {
        let levels = onLevels(in: range)
        let value = (min(max(fraction, 0), 1) * Double(range.upperBound)).rounded()
        return UInt8(min(max(value, Double(levels.lowerBound)), Double(levels.upperBound)))
    }

    /// Returns the brightness, from 0 to 1, for a level as a fraction of the range's maximum.
    public static func fraction(fromLevel level: UInt8, in range: ClosedRange<UInt8>) -> Double {
        guard range.upperBound > 0 else { return 0 }
        return Double(min(level, range.upperBound)) / Double(range.upperBound)
    }

    /// Returns the brightness range, from 0 to 1, of the levels that keep a light on.
    public static func brightnessRange(for range: ClosedRange<UInt8>) -> ClosedRange<Double> {
        let levels = onLevels(in: range)
        return fraction(fromLevel: levels.lowerBound, in: range)...fraction(fromLevel: levels.upperBound, in: range)
    }

    /// Returns the mireds (10⁶ / K) for a color temperature, clamped to a range.
    public static func mireds(fromKelvin kelvin: Double, clampedTo range: ClosedRange<UInt16> = defaultMiredsRange)
        -> UInt16
    {
        guard kelvin > 0 else { return range.upperBound }
        let value = (miredsPerKelvin / kelvin).rounded()
        return UInt16(min(max(value, Double(range.lowerBound)), Double(range.upperBound)))
    }

    /// Returns the color temperature in kelvin for a value in mireds.
    public static func kelvin(fromMireds mireds: UInt16) -> Double {
        guard mireds > 0 else { return 0 }
        return miredsPerKelvin / Double(mireds)
    }

    /// Returns the kelvin range for a mireds range; the lowest mireds are the coolest kelvin.
    public static func kelvinRange(for mireds: ClosedRange<UInt16>) -> ClosedRange<Double> {
        kelvin(fromMireds: mireds.upperBound)...kelvin(fromMireds: mireds.lowerBound)
    }

    /// Returns where a color temperature lies in a range, from 0 for the warmest to 1 for the coolest.
    public static func coolness(mireds: UInt16, in range: ClosedRange<UInt16>) -> Double {
        let span = Double(range.upperBound - range.lowerBound)
        guard span > 0 else { return 0.5 }
        let clamped = min(max(mireds, range.lowerBound), range.upperBound)
        return 1 - (Double(clamped) - Double(range.lowerBound)) / span
    }

    /// Returns the Matter `TransitionTime`, in tenths of a second, for a duration in seconds.
    public static func transitionTime(seconds: Double) -> UInt16 {
        UInt16(min(max((seconds * 10).rounded(), 0), Double(UInt16.max - 1)))
    }

    // MARK: - Color

    /// The largest value of the Color Control cluster's `CurrentHue` and `CurrentSaturation`.
    static let hueSaturationMaximum: UInt8 = 254

    /// The largest value of the Color Control cluster's `CurrentX` and `CurrentY`, which
    /// store a chromaticity coordinate times 65536.
    static let chromaticityMaximum: UInt16 = 0xFEFF
    /// The scale of `CurrentX` and `CurrentY`: a coordinate of 1 would be 65,536.
    static let chromaticityScale = 65_536.0
    /// Mireds per kelvin: mireds = 10⁶ / K, and K = 10⁶ / mireds.
    static let miredsPerKelvin = 1_000_000.0

    /// The CIE 1931 chromaticity of D65, the white point of sRGB.
    static let whitePoint = (x: 0.3127, y: 0.3290)

    /// Returns the Matter `CurrentHue` or `CurrentSaturation` value for a fraction from 0 to 1.
    static func hueSaturationValue(_ fraction: Double) -> UInt8 {
        UInt8((min(max(fraction, 0), 1) * Double(hueSaturationMaximum)).rounded())
    }

    /// Returns the fraction, from 0 to 1, for a Matter `CurrentHue` or `CurrentSaturation` value.
    static func fraction(fromHueSaturationValue value: UInt8) -> Double {
        Double(min(value, hueSaturationMaximum)) / Double(hueSaturationMaximum)
    }

    /// Returns the Matter `CurrentX` or `CurrentY` value for a chromaticity coordinate.
    static func chromaticityValue(_ coordinate: Double) -> UInt16 {
        UInt16(min(max((coordinate * chromaticityScale).rounded(), 0), Double(chromaticityMaximum)))
    }

    /// Returns the chromaticity coordinate for a Matter `CurrentX` or `CurrentY` value.
    static func coordinate(fromChromaticityValue value: UInt16) -> Double {
        Double(min(value, chromaticityMaximum)) / chromaticityScale
    }

    /// Returns the CIE 1931 chromaticity of a color shown at full brightness in sRGB.
    ///
    /// Matter's `MoveToColor` takes absolute chromaticity. ColorSync converts through a
    /// D50 profile connection space, which would tint white, so this uses the sRGB
    /// primaries and D65 white point from IEC 61966-2-1 directly.
    public static func chromaticity(of color: LightColor) -> (x: Double, y: Double) {
        let encoded = rgb(hue: color.hue, saturation: color.saturation)
        let (r, g, b) = (linearized(encoded.0), linearized(encoded.1), linearized(encoded.2))
        let x = 0.412_456_4 * r + 0.357_576_1 * g + 0.180_437_5 * b
        let y = 0.212_672_9 * r + 0.715_152_2 * g + 0.072_175_0 * b
        let z = 0.019_333_9 * r + 0.119_192_0 * g + 0.950_304_1 * b
        let sum = x + y + z
        guard sum > 0 else { return whitePoint }
        return (x / sum, y / sum)
    }

    /// Returns the sRGB hue and saturation closest to a CIE 1931 chromaticity.
    ///
    /// Chromaticities outside the sRGB gamut are clipped to it.
    public static func color(fromChromaticity x: Double, _ y: Double) -> LightColor {
        guard y > 0 else { return LightColor(hue: 0, saturation: 0) }
        let bigX = x / y
        let bigZ = (1 - x - y) / y
        let linear = (
            3.240_454_2 * bigX - 1.537_138_5 - 0.498_531_4 * bigZ,
            -0.969_266_0 * bigX + 1.876_010_8 + 0.041_556_0 * bigZ,
            0.055_643_4 * bigX - 0.204_025_9 + 1.057_225_2 * bigZ
        )
        let clipped = (max(linear.0, 0), max(linear.1, 0), max(linear.2, 0))
        let peak = max(clipped.0, clipped.1, clipped.2)
        guard peak > 0 else { return LightColor(hue: 0, saturation: 0) }
        let (r, g, b) = (clipped.0 / peak, clipped.1 / peak, clipped.2 / peak)
        return hueSaturation(red: gammaEncoded(r), green: gammaEncoded(g), blue: gammaEncoded(b))
    }

    /// Returns sRGB components, from 0 to 1, for a hue and saturation at full brightness.
    static func rgb(hue: Double, saturation: Double) -> (Double, Double, Double) {
        let sector = (hue - hue.rounded(.down)) * 6
        let fraction = sector - sector.rounded(.down)
        let (p, q, t) = (1 - saturation, 1 - saturation * fraction, 1 - saturation * (1 - fraction))
        switch Int(sector) {
        case 0: return (1, t, p)
        case 1: return (q, 1, p)
        case 2: return (p, 1, t)
        case 3: return (p, q, 1)
        case 4: return (t, p, 1)
        default: return (1, p, q)
        }
    }

    private static func hueSaturation(red: Double, green: Double, blue: Double) -> LightColor {
        let peak = max(red, green, blue)
        let span = peak - min(red, green, blue)
        guard peak > 0, span > 0 else { return LightColor(hue: 0, saturation: 0) }
        let sector: Double =
            switch peak {
            case red: (green - blue) / span
            case green: (blue - red) / span + 2
            default: (red - green) / span + 4
            }
        return LightColor(hue: sector / 6 + 1, saturation: span / peak)
    }

    private static func linearized(_ value: Double) -> Double {
        value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func gammaEncoded(_ value: Double) -> Double {
        value <= 0.003_130_8 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
    }
}

/// What a light does when power returns, stored in the On/Off cluster's `StartUpOnOff`.
public enum StartUpBehavior: String, CaseIterable, Identifiable, Sendable {
    case previous, on, off, toggle

    public var id: Self { self }

    public var title: LocalizedStringResource {
        switch self {
        case .previous: .lumen("Previous State")
        case .on: .lumen("Turn On")
        case .off: .lumen("Stay Off")
        case .toggle: .lumen("Opposite of Previous")
        }
    }

    /// The `StartUpOnOff` value, or `nil` for null, which restores the previous state.
    var matterValue: MTROnOffStartUpOnOff? {
        switch self {
        case .previous: nil
        case .on: .on
        case .off: .off
        case .toggle: .toggle
        }
    }

    /// Creates the behavior for a `StartUpOnOff` value; null and unknown values restore
    /// the previous state.
    init(matterValue: UInt8?) {
        switch matterValue.flatMap(MTROnOffStartUpOnOff.init(rawValue:)) {
        case .off: self = .off
        case .on: self = .on
        case .toggle: self = .toggle
        default: self = .previous
        }
    }
}

/// A preset brightness and color temperature, and for color scenes a color.
///
/// A light that can't show a scene's color uses its color temperature instead.
public struct LightScene: Identifiable, Hashable, Sendable {
    /// The scenes Lumen offers.
    public enum Preset: String, CaseIterable, Sendable {
        case relax, read, focus, daylight, night
        case sunset, ocean, forest
    }

    public let preset: Preset
    public let title: LocalizedStringResource
    public let symbol: String
    public let kelvin: Double
    public let brightness: Double
    /// The scene's color, or `nil` for a white scene.
    public let color: LightColor?

    public var id: Preset { preset }

    public init(_ preset: Preset) {
        self.preset = preset
        (title, symbol, kelvin, brightness, color) =
            switch preset {
            case .relax: (.lumen("Relax"), "sofa", 2700, 0.4, nil)
            case .read: (.lumen("Reading"), "book", 4000, 0.8, nil)
            case .focus: (.lumen("Focus"), "laptopcomputer", 5000, 1, nil)
            case .daylight: (.lumen("Daylight"), "sun.max", 6500, 1, nil)
            case .night: (.lumen("Night Light"), "moon.stars", 2700, 0.03, nil)
            case .sunset: (.lumen("Sunset"), "sun.horizon", 2200, 0.6, LightColor(hue: 0.07, saturation: 0.85))
            case .ocean: (.lumen("Ocean"), "water.waves", 6500, 0.7, LightColor(hue: 0.56, saturation: 0.8))
            case .forest: (.lumen("Forest"), "leaf", 4000, 0.6, LightColor(hue: 0.33, saturation: 0.7))
            }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.preset == rhs.preset }
    public func hash(into hasher: inout Hasher) { hasher.combine(preset) }

    /// Every scene, in display order.
    public static let all = Preset.allCases.map(LightScene.init)

    /// The scenes that suit lights with the given capabilities: color scenes only when at
    /// least one of the lights can show a color.
    public static func all(for capabilities: LightCapabilities) -> [LightScene] {
        capabilities.supportsColor ? all : all.filter { $0.color == nil }
    }
}

extension LocalizedStringResource {
    /// Returns a resource that resolves in LumenKit's String Catalog.
    static func lumen(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .atURL(Bundle.module.bundleURL))
    }
}
