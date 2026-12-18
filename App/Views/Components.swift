import LumenKit
import SwiftUI

// MARK: - Light appearance

extension LightAccessory {
    /// The SF Symbol for the light's kind and state.
    var symbolName: String {
        kind.symbolName(isOn: isOn, isReachable: reachability != .unreachable)
    }

    /// A short status line, such as "On · 60% · 4000 K".
    var statusText: String {
        switch reachability {
        case .unreachable: return String(localized: "No Response")
        case .unknown where !isOn: return String(localized: "Connecting…")
        default: break
        }
        guard isOn else { return String(localized: "Off") }
        var parts = [String(localized: "On")]
        if capabilities.contains(.brightness) {
            parts.append(brightness.formatted(.percent.precision(.fractionLength(0))))
        }
        if showsColor {
            parts.append(String(localized: "Color"))
        } else if capabilities.contains(.colorTemperature) {
            parts.append(kelvinText())
        }
        return parts.joined(separator: " · ")
    }

    /// A Boolean value that indicates whether the light currently shows a color rather
    /// than a white.
    var showsColor: Bool {
        capabilities.supportsColor && colorMode == .color
    }

    /// The color temperature, rounded to 100 K and formatted for the current locale.
    func kelvinText() -> String {
        kelvin.kelvinText()
    }

    /// The approximate color of the emitted light, for symbols and text.
    var lightTint: Color {
        showsColor ? Color.lightTint(color) : Color.lightTint(coolness: whiteCoolness)
    }

    /// The color of the emitted light, for fills and glows.
    var glowColor: Color {
        showsColor ? Color.lightGlow(color) : Color.lightGlow(coolness: whiteCoolness)
    }

    /// Where the light's white lies between warm (0) and cool (1).
    private var whiteCoolness: Double {
        capabilities.whiteCoolness(coolness)
    }
}

extension Color {
    /// The hues around the color wheel, for a hue track.
    static let hueGradient = Gradient(
        colors: stride(from: 0, through: 1, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) })

    /// The colors of a hue from white to full saturation, for a saturation track.
    static func saturationGradient(hue: Double) -> Gradient {
        Gradient(colors: [.white, Color(hue: hue, saturation: 1, brightness: 1)])
    }
}

extension Double {
    /// The value as a color temperature in kelvin, rounded to 100 K and formatted for
    /// the current locale.
    func kelvinText() -> String {
        Measurement(value: rounded(toNearest: 100), unit: UnitTemperature.kelvin).formatted(.kelvin())
    }
}

extension FormatStyle where Self == Measurement<UnitTemperature>.FormatStyle {
    /// Formats a color temperature in kelvin, without converting it to the locale's unit.
    static func kelvin(width: Measurement<UnitTemperature>.FormatStyle.UnitWidth = .abbreviated) -> Self {
        .measurement(width: width, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
    }
}

extension Double {
    func rounded(toNearest step: Double) -> Double {
        (self / step).rounded() * step
    }
}

// MARK: - Power switch

/// A round button that turns a light on or off: the light's orb, lit with its color.
struct LightPowerButton: View {
    let light: LightAccessory
    var diameter: CGFloat = 36

    var body: some View {
        Toggle(isOn: Binding(get: { light.isOn }, set: { on in Task { await light.setPower(on) } })) {
            Text("Power, \(light.name)")
        }
        .toggleStyle(
            LightPowerToggleStyle { isOn in
                LightOrb(
                    symbol: light.symbolName, kind: light.kind, glow: light.glowColor, brightness: light.brightness,
                    isOn: isOn,
                    diameter: diameter)
            }
        )
        .disabled(!light.isReachable)
    }
}

// MARK: - Context menu

/// The commands for one light, for its context menu wherever it appears.
struct LightContextMenu: View {
    @Environment(AppState.self) private var appState
    let light: LightAccessory

    var body: some View {
        Button(light.isOn ? "Turn Off" : "Turn On", systemImage: light.isOn ? "lightbulb" : "lightbulb.fill") {
            Task { await light.toggle() }
        }
        .disabled(!light.isReachable)
        if light.supportsIdentify {
            Button("Identify Light", systemImage: "scope") {
                Task { await light.identify() }
            }
            .disabled(!light.isReachable)
        }
        RoomMenu(light: light)
        Divider()
        Button("Remove from Lumen…", systemImage: "trash", role: .destructive) {
            appState.lightPendingRemoval = light
        }
    }
}

// MARK: - Light controls

/// The brightness control of a light: a capsule that fills with the light's color.
///
/// Each control stands alone, so a light that lacks a feature can leave it out.
struct BrightnessSlider: View {
    let light: LightAccessory
    /// Whether the title and value appear above the slider.
    var showsTitle = true

    var body: some View {
        CommandSlider(
            title: Text("Brightness"),
            accessibilityLabel: showsTitle ? Text("Brightness") : Text("Brightness, \(light.name)"),
            value: light.brightness, range: light.brightnessRange,
            track: .fill(light.isOn ? light.glowColor : .textTertiary),
            minimumSymbol: "sun.min", maximumSymbol: "sun.max",
            showsTitle: showsTitle,
            format: { $0.formatted(.percent.precision(.fractionLength(0))) },
            send: { await light.setBrightness($0) }
        )
    }
}

/// The color temperature control of a light: a capsule with the colors of light from
/// warm to cool.
struct TemperatureSlider: View {
    let light: LightAccessory
    /// Whether the title and value appear above the slider.
    var showsTitle = true

    var body: some View {
        CommandSlider(
            title: Text("Color Temperature"),
            accessibilityLabel: showsTitle
                ? Text("Color Temperature") : Text("Color Temperature, \(light.name)"),
            value: light.kelvin, range: light.kelvinRange,
            track: .gradient(Color.lightGlowGradient),
            minimumSymbol: "flame", maximumSymbol: "snowflake",
            showsTitle: showsTitle,
            format: { $0.kelvinText() },
            send: { await light.setKelvin($0.rounded(toNearest: 50)) }
        )
    }
}

/// The hue control of a color light: a capsule with the colors of the color wheel.
struct HueSlider: View {
    let light: LightAccessory
    /// Whether the title and value appear above the slider.
    var showsTitle = true

    var body: some View {
        CommandSlider(
            title: Text("Color"),
            accessibilityLabel: showsTitle ? Text("Color") : Text("Color, \(light.name)"),
            value: light.color.hue, range: 0...1,
            track: .gradient(Color.hueGradient),
            minimumSymbol: "paintpalette", maximumSymbol: "paintpalette.fill",
            showsTitle: showsTitle,
            format: {
                Measurement(value: ($0 * 360).rounded(), unit: UnitAngle.degrees)
                    .formatted(.measurement(width: .narrow, usage: .asProvided))
            },
            send: { hue in
                // A light showing a white has no saturation to keep, so the hue shows fully.
                let saturation = light.showsColor ? light.color.saturation : 1
                await light.setColor(LightColor(hue: hue, saturation: saturation))
            }
        )
    }
}

/// The saturation control of a color light: a capsule from white to the light's hue.
struct SaturationSlider: View {
    let light: LightAccessory
    /// Whether the title and value appear above the slider.
    var showsTitle = true

    var body: some View {
        CommandSlider(
            title: Text("Saturation"),
            accessibilityLabel: showsTitle ? Text("Saturation") : Text("Saturation, \(light.name)"),
            value: light.showsColor ? light.color.saturation : 0, range: 0...1,
            track: .gradient(Color.saturationGradient(hue: light.color.hue)),
            minimumSymbol: "circle", maximumSymbol: "circle.fill",
            showsTitle: showsTitle,
            format: { $0.formatted(.percent.precision(.fractionLength(0))) },
            send: { await light.setColor(LightColor(hue: light.color.hue, saturation: $0)) }
        )
    }
}

/// The controls a light supports, each on its own: brightness, color temperature and
/// color.
///
/// A light that only switches on and off has none, and the view is empty.
struct LightAdjustments: View {
    let light: LightAccessory
    /// Whether each slider shows its title and value above it.
    var showsTitles = true
    /// Whether to leave out saturation, for compact places such as the menu bar.
    var isCompact = false

    var body: some View {
        if light.capabilities.contains(.brightness) {
            BrightnessSlider(light: light, showsTitle: showsTitles)
        }
        if light.capabilities.contains(.colorTemperature) {
            TemperatureSlider(light: light, showsTitle: showsTitles)
        }
        if light.capabilities.supportsColor {
            HueSlider(light: light, showsTitle: showsTitles)
            if !isCompact {
                SaturationSlider(light: light, showsTitle: showsTitles)
            }
        }
    }
}

/// A capsule slider that sends its value as a command while the person drags.
///
/// The slider keeps its own value during the drag and sends it once the value rests for
/// ``settleDelay``, because Thread is a low-bandwidth mesh, plus once on release. The title shows
/// the value live, as the Human Interface Guidelines suggest for sliders.
struct CommandSlider: View {
    /// How long the value rests during a drag before the slider sends it.
    static let settleDelay = Duration.milliseconds(150)

    let title: Text
    let accessibilityLabel: Text
    let value: Double
    let range: ClosedRange<Double>
    let track: CapsuleSlider.Track
    let minimumSymbol: String
    let maximumSymbol: String
    var showsTitle = true
    let format: (Double) -> String
    let send: (Double) async -> Void

    @State private var draft: Double?
    @State private var lastSent: Double?
    @State private var isEditing = false

    var body: some View {
        let current = draft ?? value
        VStack(alignment: .leading, spacing: Spacing.small) {
            if showsTitle {
                HStack(alignment: .firstTextBaseline) {
                    Eyebrow(title)
                    Spacer()
                    Text(format(current))
                        .font(TypeScale.readout)
                        .foregroundStyle(.textPrimary)
                        .contentTransition(.numericText())
                }
                .accessibilityHidden(true)
            }
            CapsuleSlider(
                value: Binding(get: { current }, set: { draft = $0 }),
                range: range, track: track, label: accessibilityLabel, valueText: format(current),
                minimumSymbol: minimumSymbol, maximumSymbol: maximumSymbol,
                onEditingChanged: editingChanged
            )
        }
        .task(id: draft) {
            guard let draft else { return }
            try? await Task.sleep(for: Self.settleDelay)
            guard !Task.isCancelled else { return }
            await sendOnce(draft)
        }
    }

    private func editingChanged(_ editing: Bool) {
        isEditing = editing
        guard !editing, let final = draft else { return }
        Task { await sendOnce(final) }
    }

    /// Sends a value unless it was just sent, and ends the draft once editing stops.
    private func sendOnce(_ value: Double) async {
        if value != lastSent {
            lastSent = value
            await send(value)
        }
        if !isEditing, draft == value { draft = nil }
    }
}

// MARK: - Scenes

/// A tile for each scene, tinted with the scene's light.
///
/// Color scenes appear only when at least one of the lights can show a color.
struct SceneGrid: View {
    /// What the lights the scenes apply to can do.
    let capabilities: LightCapabilities
    let apply: (LightScene) async -> Void

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Layout.sceneTileMinimumWidth), spacing: Spacing.small)],
            spacing: Spacing.small
        ) {
            ForEach(LightScene.all(for: capabilities)) { scene in
                SceneTile(scene: scene, apply: apply)
            }
        }
    }
}

/// A scene's tile, lit with the scene's light; its symbol bounces when the scene is applied.
private struct SceneTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scene: LightScene
    let apply: (LightScene) async -> Void

    @State private var timesApplied = 0

    /// One height for every scene's symbol, so tiles in a row match whatever the symbol.
    private static let symbolHeight: CGFloat = 22

    var body: some View {
        Button {
            timesApplied += 1
            Task { await apply(scene) }
        } label: {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Image(systemName: scene.symbol)
                    .font(TypeScale.glyph)
                    .frame(height: Self.symbolHeight)
                    .foregroundStyle(scene.tint)
                    .shadow(color: scene.glow.opacity(0.7), radius: Halo.medium)
                    .symbolEffect(.bounce, value: timesApplied)
                    .symbolEffectsRemoved(reduceMotion)
                VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
                    Text(scene.title)
                        .font(TypeScale.bodyEmphasized)
                        .foregroundStyle(.textPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    // The light and the brightness on their own lines, so every tile
                    // reads the same and neither value is ever cut off.
                    VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
                        Text(scene.lightSummary)
                        Text(scene.brightnessSummary)
                    }
                    .font(TypeScale.readout)
                    .foregroundStyle(.textSecondary)
                    .lineLimit(1)
                }
            }
            .padding(Spacing.small)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(TileButtonStyle(tint: scene.glow, intensity: 0, cornerRadius: Radius.module))
        .help(scene.summary)
        .accessibilityLabel(Text(scene.title))
        .accessibilityHint(Text(scene.summary))
    }
}

extension LightScene {
    /// The scene's light, such as "2700 K", or Color for a color scene.
    var lightSummary: String {
        color == nil ? kelvin.kelvinText() : String(localized: "Color")
    }

    /// The scene's brightness, such as "40%".
    var brightnessSummary: String {
        brightness.formatted(.percent.precision(.fractionLength(0)))
    }

    /// The scene's color temperature and brightness, such as "2700 K, 40%", with a note
    /// that white lights use the temperature for a color scene.
    var summary: String {
        let percent = brightness.formatted(.percent.precision(.fractionLength(0)))
        guard color != nil else { return String(localized: "\(kelvin.kelvinText()), \(percent)") }
        return String(localized: "Color, \(percent); white lights use \(kelvin.kelvinText())")
    }
}

// MARK: - Thread network status

/// Whether the network has a Thread border router, which Lumen needs to reach its lights.
///
/// A Mac has no Thread radio, so a missing border router is the most common reason a
/// light can't be added or doesn't respond.
struct ThreadNetworkStatus: View {
    @State private var browser = DemoMode.borderRouterBrowser()

    var body: some View {
        content
            .onAppear { browser.start() }
            .onDisappear { browser.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if !browser.borderRouters.isEmpty {
            row(status: .positive) {
                Text(foundTitle)
                    .foregroundStyle(.textPrimary)
            }
        } else if browser.isSearching {
            row(status: nil) {
                Text("Looking for a Thread border router…")
                    .foregroundStyle(.textSecondary)
            }
        } else {
            row(status: .caution) {
                Text("No Thread border router found")
                    .foregroundStyle(.textPrimary)
                Text(
                    "Lumen reaches lights through a Thread border router on the same network as this Mac. Many smart home hubs, speakers, and TVs act as one."
                )
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A status line with a dot, or a spinner while the search runs.
    private func row(status: StatusDot.Status?, @ViewBuilder text: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            if let status {
                StatusDot(status: status)
            } else {
                ProgressView()
                    .controlSize(.mini)
            }
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                text()
            }
            .font(TypeScale.bodyEmphasized)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var foundTitle: String {
        let networks = ThreadBorderRouter.networkNames(of: browser.borderRouters)
        guard !networks.isEmpty else { return String(localized: "Thread border router found") }
        return String(localized: "Thread network: \(networks.formatted(.list(type: .and)))")
    }
}
