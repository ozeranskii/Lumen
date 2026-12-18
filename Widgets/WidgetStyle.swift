import LumenKit
import SwiftUI
import WidgetKit

// The light's symbol and colors come from Shared, so widgets match the app.

extension LightSnapshot {
    /// The SF Symbol for the light's kind and state.
    var symbolName: String {
        kind.symbolName(isOn: isOn, isReachable: isReachable)
    }

    /// The color of the emitted light, for the glow.
    var glowColor: Color {
        showsColor ? Color.lightGlow(color) : Color.lightGlow(coolness: capabilities.whiteCoolness(coolness))
    }

    /// A short status, such as "On · 60%"; brightness appears only for lights that dim.
    var statusText: String {
        guard isReachable else { return String(localized: "No Response") }
        guard isOn else { return String(localized: "Off") }
        guard capabilities.contains(.brightness) else { return String(localized: "On") }
        return [String(localized: "On"), brightness.formatted(.percent.precision(.fractionLength(0)))]
            .joined(separator: " · ")
    }
}

/// The light's symbol in a round, lit button, like the orb in the app.
struct LightOrb: View {
    let light: LightSnapshot
    let diameter: CGFloat

    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isLit: Bool { light.isOn && light.isReachable }

    var body: some View {
        ZStack {
            Circle()
                .fill(fill)
                .widgetAccentable(isLit)
            Image(systemName: light.symbolName)
                .font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(isLit ? Color.onAccent : Color.textSecondary)
        }
        .frame(width: diameter, height: diameter)
        .shadow(
            color: renderingMode == .fullColor && isLit ? light.glowColor.opacity(0.6) : .clear, radius: diameter / 3
        )
        .accessibilityHidden(true)
    }

    private var fill: Color {
        guard isLit else { return renderingMode == .fullColor ? .surfaceRaised : .primary.opacity(0.15) }
        return renderingMode == .fullColor ? light.glowColor : .primary
    }
}

/// A thin bar showing a brightness from 0 to 1.
struct BrightnessBar: View {
    let light: LightSnapshot

    var body: some View {
        Capsule()
            .fill(.primary.opacity(0.15))
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(light.isOn ? AnyShapeStyle(light.glowColor) : AnyShapeStyle(.secondary))
                        .frame(width: proxy.size.width * (light.isOn ? light.brightness : 0))
                        .widgetAccentable()
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
    }
}
