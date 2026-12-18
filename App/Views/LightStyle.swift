import LumenKit
import SwiftUI

// The visual building blocks of Lumen's controls. They take plain values, not lights,
// so they stay small and reusable, and they're built on standard SwiftUI primitives:
// buttons, toggles and a slider representation, so keyboard and VoiceOver keep working.

// MARK: - Motion

/// Lumen's animations, which follow the light's real changes and fall back to short
/// fades, or none, when Reduce Motion is on.
enum Motion {
    /// A light turning on or off: a soft spring, or a short fade.
    static func power(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.25)
    }

    /// A color or brightness that changes, here or in another app: a smooth glide, or a
    /// short fade.
    static func change(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.4)
    }

    /// A control that moves to a value set elsewhere: a glide, or no movement.
    static func value(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.3)
    }
}

// MARK: - Capsule slider

/// A large capsule slider in the style of Control Center.
///
/// The track either fills with the light's color from its leading edge, glowing like a
/// filament, or shows a gradient with a knob; symbols sit inside the track. The Human
/// Interface Guidelines allow custom track colors and icons when they communicate intent;
/// VoiceOver and Voice Control see a standard `Slider`, and the arrow keys adjust it when
/// it has keyboard focus, which it takes only with keyboard navigation turned on.
struct CapsuleSlider: View {
    /// How far an arrow key moves the value, as a fraction of the range.
    static let keyboardStep = 0.05

    /// How the track shows the value.
    enum Track {
        /// A track that fills with the color up to the value.
        case fill(Color)
        /// A gradient track with a knob at the value.
        case gradient(Gradient)
    }

    @Binding var value: Double
    let range: ClosedRange<Double>
    let track: Track
    let label: Text
    let valueText: String
    let minimumSymbol: String
    let maximumSymbol: String
    var onEditingChanged: (Bool) -> Void = { _ in }

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isDragging = false

    private var height: CGFloat {
        switch controlSize {
        case .mini, .small: 28
        default: 40
        }
    }

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let travel = max(proxy.size.width - height, 0)
            let filled = height + travel * fraction
            ZStack(alignment: .leading) {
                trackBackground
                if case .fill(let color) = track {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing)
                        )
                        .overlay(alignment: .trailing) {
                            // The bright edge of the fill, like a filament, until it
                            // reaches the symbol at the end.
                            if filled < proxy.size.width - height {
                                Capsule()
                                    .fill(.white.opacity(0.85))
                                    .frame(width: 3, height: height * 0.45)
                                    .padding(.trailing, height * 0.28)
                            }
                        }
                        .frame(width: filled)
                        .shadow(color: color.opacity(isEnabled ? 0.45 : 0), radius: 10)
                }
                symbols(coversMaximum: filled > proxy.size.width - height * 0.6)
                if case .gradient = track {
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                        .padding(Spacing.xxSmall)
                        .frame(width: height, height: height)
                        .offset(x: travel * fraction)
                }
            }
            // Values that arrive from the light glide; the person's own drag doesn't lag.
            .animation(isDragging ? nil : Motion.value(reduceMotion: reduceMotion), value: value)
            .clipShape(.capsule)
            .overlay { Hairline(shape: Capsule()) }
            .overlay {
                if isFocused {
                    Capsule().strokeBorder(Color.accent, lineWidth: 2)
                }
            }
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let position = (drag.location.x - height / 2) / max(travel, 1)
                        setFraction(position)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: height)
        .opacity(isEnabled ? 1 : Opacity.disabled)
        // Like a system slider, it takes keyboard focus only when keyboard navigation is on
        // in System Settings, so a panel or page doesn't open with a slider focused.
        .focusable(isEnabled, interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left, .down: setFraction(fraction - Self.keyboardStep)
            case .right, .up: setFraction(fraction + Self.keyboardStep)
            @unknown default: break
            }
        }
        .accessibilityRepresentation {
            Slider(value: $value, in: range, label: { label }, onEditingChanged: onEditingChanged)
                .accessibilityValue(valueText)
        }
    }

    @ViewBuilder
    private var trackBackground: some View {
        switch track {
        case .fill:
            Capsule().fill(.recess)
        case .gradient(let gradient):
            Capsule().fill(LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing))
        }
    }

    /// The symbols at both ends; they turn dark where the bright fill or gradient lies
    /// beneath them.
    private func symbols(coversMaximum: Bool) -> some View {
        HStack {
            Image(systemName: minimumSymbol)
                .foregroundStyle(onLight)
            Spacer()
            Image(systemName: maximumSymbol)
                .foregroundStyle(isGradient || coversMaximum ? onLight : Color.textTertiary)
        }
        .font(.system(size: height * 0.36, weight: .semibold))
        .padding(.horizontal, height * 0.32)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var isGradient: Bool {
        if case .gradient = track { true } else { false }
    }

    private var onLight: Color { .black.opacity(0.6) }

    private func setFraction(_ fraction: Double) {
        let clamped = min(max(fraction, 0), 1)
        value = range.lowerBound + (range.upperBound - range.lowerBound) * clamped
    }
}

// MARK: - Light glow

/// A light's orb in a soft bloom of its color, stronger the brighter the light is.
///
/// The bloom grows when the light turns on and breathes while the light identifies
/// itself, in step with the blinking light.
struct LightGlow: View {
    let symbol: String
    /// The kind of device, for how the symbol moves as it turns on or off.
    var kind: LightKind = .light
    /// The color of the emitted light.
    let glow: Color
    let brightness: Double
    let isOn: Bool
    /// Whether the glow breathes, while the light blinks to identify itself.
    var isPulsing = false
    var diameter: CGFloat = 96

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPulsing && !reduceMotion {
                halo.phaseAnimator([1.0, 0.35]) { halo, opacity in
                    halo.opacity(opacity)
                } animation: { _ in
                    .easeInOut(duration: 0.6)
                }
            } else {
                halo
            }
            LightOrb(symbol: symbol, kind: kind, glow: glow, brightness: brightness, isOn: isOn, diameter: diameter)
        }
        .frame(width: diameter * 2, height: diameter * 2)
        .animation(Motion.power(reduceMotion: reduceMotion), value: isOn)
        .animation(Motion.change(reduceMotion: reduceMotion), value: brightness)
    }

    private var halo: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [glow.opacity(isOn ? 0.3 + 0.45 * brightness : 0), glow.opacity(0)],
                    center: .center, startRadius: diameter * 0.35, endRadius: diameter * 1.1
                )
            )
            .frame(width: diameter * 2.2, height: diameter * 2.2)
            .scaleEffect(isOn || reduceMotion ? 1 : 0.6)
    }
}

/// A light as a glowing orb: white-hot in the middle and its color at the rim while it's
/// on, an unlit glass bulb while it's off.
struct LightOrb: View {
    let symbol: String
    /// The kind of device, for how the symbol moves as it turns on or off.
    var kind: LightKind = .light
    let glow: Color
    var brightness: Double = 1
    let isOn: Bool
    let diameter: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isOn {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [glow.mix(with: .white, by: 0.65), glow, glow.mix(with: .black, by: 0.15)],
                            center: UnitPoint(x: 0.42, y: 0.36), startRadius: 0, endRadius: diameter * 0.62)
                    )
                    .shadow(color: glow.opacity(0.35 + 0.4 * brightness), radius: diameter * 0.28)
            } else {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.surfaceRaised, Color.surface], center: UnitPoint(x: 0.4, y: 0.3),
                            startRadius: 0, endRadius: diameter * 0.6)
                    )
                    .overlay { Hairline(shape: Circle()) }
            }
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.42, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(isOn ? Color.black.opacity(0.62) : Color.textTertiary)
                .powerEffect(kind, isOn: isOn, reduceMotion: reduceMotion)
        }
        .animation(Motion.power(reduceMotion: reduceMotion), value: isOn)
        .frame(width: diameter, height: diameter)
        .contentShape(.circle)
        .accessibilityHidden(true)
    }
}

// MARK: - Power toggle style

/// A toggle drawn as the light itself, such as its orb or its glow, that turns it on or
/// off when clicked.
///
/// As a toggle style, it keeps the toggle's accessibility.
struct LightPowerToggleStyle<Light: View>: ToggleStyle {
    /// Draws the light, on or off.
    @ViewBuilder let light: (_ isOn: Bool) -> Light

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            light(configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation(of: configuration)
        .help(configuration.isOn ? Text("Turn Off") : Text("Turn On"))
    }
}

// MARK: - Tiles

/// A dark tile lit from its top leading corner by a light's color, for light and scene
/// buttons.
///
/// Tiles without a tint stay unlit, so color always stands for light that's on.
struct TileButtonStyle: ButtonStyle {
    /// The tint, or `nil` for an unlit tile.
    let tint: Color?
    /// How strongly the tile shows the tint, from 0 to 1.
    var intensity: Double = 1
    var cornerRadius: CGFloat = Radius.tile

    func makeBody(configuration: Configuration) -> some View {
        TileBackground(
            content: configuration.label, isPressed: configuration.isPressed,
            tint: tint, intensity: intensity, cornerRadius: cornerRadius)
    }
}

private struct TileBackground<Content: View>: View {
    let content: Content
    let isPressed: Bool
    let tint: Color?
    let intensity: Double
    let cornerRadius: CGFloat

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    ZStack {
                        Rectangle().fill(isHovered ? Color.surfaceRaised : Color.surface)
                        if let tint {
                            RadialGradient(
                                colors: [tint.opacity(glowStrength), tint.opacity(0)],
                                center: .topLeading, startRadius: 0,
                                endRadius: max(proxy.size.width, proxy.size.height) * 0.95)
                        }
                    }
                }
                .clipShape(shape)
            }
            .overlay {
                if let tint, contrast != .increased {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [tint.opacity(0.25 + 0.35 * intensity), Color.hairline],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Hairline(shape: shape)
                }
            }
            .contentShape(shape)
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.2), value: isPressed)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .animation(Motion.change(reduceMotion: reduceMotion), value: tint)
            .animation(Motion.change(reduceMotion: reduceMotion), value: intensity)
    }

    /// Increase Contrast dims the glow, so text keeps its contrast.
    private var glowStrength: Double {
        (0.1 + 0.2 * intensity) * (contrast == .increased ? 0.4 : 1)
    }
}
