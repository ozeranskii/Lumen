import LumenKit
import SwiftUI

// Compiled into the app and the widget extension, so a light looks the same in both.

/// The blur radii of the halos that lit symbols and dots cast.
enum Halo {
    /// A dot or small symbol, such as a light's dot in the sidebar.
    static let small: CGFloat = 4
    /// A symbol on a tile or chip.
    static let medium: CGFloat = 6
    /// A badge or orb.
    static let large: CGFloat = 12
}

extension LightKind {
    /// Returns the SF Symbol for a light of this kind in a state.
    ///
    /// The symbol's shape changes too, so color isn't the only cue.
    func symbolName(isOn: Bool, isReachable: Bool) -> String {
        switch self {
        case .light where !isReachable: "lightbulb.slash"
        case .light: isOn ? "lightbulb.fill" : "lightbulb"
        case .outlet: isOn && isReachable ? "powerplug.fill" : "powerplug"
        case .mountedControl: isOn && isReachable ? "lightswitch.on.fill" : "lightswitch.off"
        }
    }
}

extension View {
    /// Animates a light's symbol as the device it stands for turns on or off.
    ///
    /// Symbols change with Magic Replace, which keeps what the two have in common, so a
    /// mounted control's rocker flips in place. A bulb then bounces up as it lights, and a
    /// plug bounces down as if pushed into its socket. With Reduce Motion, symbols change
    /// without moving.
    func powerEffect(_ kind: LightKind, isOn: Bool, reduceMotion: Bool) -> some View {
        modifier(PowerEffect(kind: kind, isOn: isOn))
            .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
            .symbolEffectsRemoved(reduceMotion)
    }
}

private struct PowerEffect: ViewModifier {
    let kind: LightKind
    let isOn: Bool

    func body(content: Content) -> some View {
        switch kind {
        case .light: content.symbolEffect(.bounce.up, value: isOn)
        case .outlet: content.symbolEffect(.bounce.down, value: isOn)
        case .mountedControl: content
        }
    }
}

extension LightCapabilities {
    /// Returns where a light's white lies between warm (0) and cool (1).
    ///
    /// A light without tunable white counts as a warm white, like most fixed-white bulbs.
    func whiteCoolness(_ coolness: Double) -> Double {
        contains(.colorTemperature) ? coolness : 0.3
    }
}

extension LightScene {
    /// Where the scene's color temperature lies between warm (0) and cool (1), for its tint.
    var coolness: Double { min(max((kelvin - 2700) / 3800, 0), 1) }

    /// The color of the scene's light, for symbols and text.
    var tint: Color {
        color.map(Color.lightTint) ?? Color.lightTint(coolness: coolness)
    }

    /// The color of the scene's light, for fills and glows.
    var glow: Color {
        color.map(Color.lightGlow) ?? Color.lightGlow(coolness: coolness)
    }
}

extension Color {
    /// Returns a white between warm (0) and cool (1) for symbols and text.
    ///
    /// The asset catalog colors have deeper Increase Contrast variants, so symbols stay
    /// legible.
    static func lightTint(coolness: Double) -> Color {
        Color.lightWarm.mix(with: .lightCool, by: coolness, in: .perceptual)
    }

    /// Returns the color of light between warm (0) and cool (1) for fills and glows.
    ///
    /// Like white light, it passes through a neutral white instead of mixing warm and
    /// cool into gray.
    static func lightGlow(coolness: Double) -> Color {
        coolness < 0.5
            ? Color.glowWarm.mix(with: .glowNeutral, by: coolness * 2, in: .perceptual)
            : Color.glowNeutral.mix(with: .glowCool, by: (coolness - 0.5) * 2, in: .perceptual)
    }

    /// The colors of light from warm to cool, for a color temperature track.
    static let lightGlowGradient = Gradient(colors: [.glowWarm, .glowNeutral, .glowCool])

    /// Returns the color of a colored light for fills and glows.
    static func lightGlow(_ color: LightColor) -> Color {
        Color(hue: color.hue, saturation: color.saturation, brightness: 1)
    }

    /// Returns the color of a colored light for symbols and text, a little deeper so it
    /// stays legible.
    static func lightTint(_ color: LightColor) -> Color {
        Color(hue: color.hue, saturation: max(color.saturation, 0.35), brightness: 0.85)
    }
}
