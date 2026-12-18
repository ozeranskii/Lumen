import SwiftUI

// Lumen's visual language: a dark stage where the only color comes from the lights.
//
// The stage is the content layer and is Lumen's own; the sidebar, toolbar and menu bar
// panel are the system's Liquid Glass, which never appears in the content.
//
// Colors are asset catalog tokens with Increase Contrast variants: `Canvas`, `Recess`,
// `Surface` and `SurfaceRaised` step up in lightness for elevation, `Hairline` draws
// borders, and the `Text…` tokens meet WCAG AA on every surface. The accent, an amber
// filament, marks the primary action.

// MARK: - Type scale

/// Lumen's type scale: SF Pro Rounded for titles, SF Pro for reading and SF Mono for
/// values and the small uppercase labels that name each group.
enum TypeScale {
    /// The title of a page, such as a light's name.
    static let display = Font.system(size: 34, weight: .bold, design: .rounded)
    /// The title of a sheet or panel.
    static let title = Font.system(size: 22, weight: .semibold, design: .rounded)
    /// The name of a tile or card.
    static let headline = Font.system(size: 14, weight: .semibold)
    static let body = Font.system(size: 13)
    static let bodyEmphasized = Font.system(size: 13, weight: .medium)
    static let callout = Font.system(size: 12)
    /// A small uppercase label that names a group; use it through ``Eyebrow``.
    static let label = Font.system(size: 10.5, weight: .semibold, design: .monospaced)
    /// A value, such as "60%" or "4000 K".
    static let readout = Font.system(size: 12, weight: .medium, design: .monospaced)
    /// The title of a small panel, such as the menu bar panel.
    static let panelTitle = Font.system(size: 15, weight: .semibold, design: .rounded)
    /// A code typed into a large field, such as a setup code.
    static let entry = Font.system(size: 17, weight: .medium, design: .monospaced)
    /// A symbol that heads a tile or card.
    static let glyph = Font.system(size: 17, weight: .medium)
    /// A symbol on a small control, such as a scene button in the menu bar panel.
    static let smallGlyph = Font.system(size: 14, weight: .medium)
    /// The chevron of a menu pill, and the symbol of a status dot.
    static let chevron = Font.system(size: 9, weight: .bold)
    static let statusGlyph = Font.system(size: 12, weight: .semibold)
}

// MARK: - Spacing and radii

/// The spacing steps, on a 4-point grid.
enum Spacing {
    /// The gap between lines that belong together, such as a title and its detail.
    static let xxxSmall: CGFloat = 2
    static let xxSmall: CGFloat = 4
    static let xSmall: CGFloat = 8
    static let small: CGFloat = 12
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
    static let xLarge: CGFloat = 32
}

/// The corner radii, from inline controls to panels.
enum Radius {
    static let control: CGFloat = 10
    /// Scene tiles and the menu bar panel's modules.
    static let module: CGFloat = 16
    static let tile: CGFloat = 20
    static let card: CGFloat = 22
}

/// Opacities with a meaning of their own.
enum Opacity {
    /// A control that can't be used right now.
    static let disabled = 0.4
}

/// The size of the main window's fixed parts.
enum Layout {
    /// The sidebar's width: people can resize it within these bounds, or hide it.
    static let sidebarWidth: CGFloat = 240
    static let sidebarMinimumWidth: CGFloat = 200
    static let sidebarMaximumWidth: CGFloat = 320
    /// The width of the light settings inspector.
    static let settingsPanelWidth: CGFloat = 320
    /// The narrowest the stage gets, beside the sidebar and an open settings inspector.
    static let stageMinimumWidth: CGFloat = 440
    /// The main window's minimum size, which leaves room for the settings inspector so
    /// opening it never squeezes the stage.
    static let windowMinimumWidth: CGFloat = sidebarWidth + stageMinimumWidth + settingsPanelWidth
    static let windowMinimumHeight: CGFloat = 580
    /// The widest a light's page gets, so its controls stay within reach of the eye.
    static let pageMaximumWidth: CGFloat = 720
    /// The diameter of a round icon button in a panel.
    static let iconButton: CGFloat = 28
    /// The height of a large entry field, and of a scene chip in the menu bar panel.
    static let entryHeight: CGFloat = 40
    static let fieldHeight: CGFloat = 32
    static let chipHeight: CGFloat = 36
    /// The page margin of the main window's content.
    static let pageMargin: CGFloat = 40
    /// The width of the menu bar extra's panel, and the orb on each of its modules.
    static let menuBarPanelWidth: CGFloat = 340
    static let menuBarOrb: CGFloat = 32
    /// The light on a light's page, and the one on its tile in the overview.
    static let heroOrb: CGFloat = 112
    static let tileOrb: CGFloat = 40
    /// The light that greets a first run, and the one beside a state with nothing to show.
    static let welcomeOrb: CGFloat = 84
    static let stateOrb: CGFloat = 64
    /// The badge that heads a sheet.
    static let sheetBadge: CGFloat = 44
    /// A scene tile's narrowest width, and a light tile's range and minimum height.
    static let sceneTileMinimumWidth: CGFloat = 120
    static let lightTileMinimumWidth: CGFloat = 200
    static let lightTileMaximumWidth: CGFloat = 320
    static let lightTileMinimumHeight: CGFloat = 148
    /// The height of a light tile's brightness meter.
    static let meterHeight: CGFloat = 3
    /// The widest a column of text and cards gets on the stage, and the widest a message.
    static let readableWidth: CGFloat = 600
    static let messageWidth: CGFloat = 440
    /// The setup-code sheet's size, which fits within the main window's minimum height
    /// (its content scrolls), and the Settings window's width.
    static let sheetSize = CGSize(width: 520, height: 560)
    /// The diagnostics sheet's size, which also fits the main window; it scrolls when
    /// the device reports more.
    static let diagnosticsSheetSize = CGSize(width: 600, height: 560)
    static let settingsWindowWidth: CGFloat = 500
}

// MARK: - Sheets

/// The lit badge that heads a sheet, with the sheet's symbol.
struct SheetBadge: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(TypeScale.glyph)
            .foregroundStyle(.onAccent)
            .frame(width: Layout.sheetBadge, height: Layout.sheetBadge)
            .background(Color.accent.gradient, in: .circle)
            .shadow(color: .accent.opacity(0.5), radius: Halo.large)
            .accessibilityHidden(true)
    }
}

/// A sheet's buttons, on a recessed bar along its bottom edge, where the Human Interface
/// Guidelines place a sheet's buttons in macOS.
struct SheetActionBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: Spacing.xSmall) { content }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .background(.recess)
            .overlay(alignment: .top) {
                Rectangle().fill(.hairline).frame(height: 1)
            }
    }
}

// MARK: - Labels

/// A small uppercase label in SF Mono that names a group, like the labels on a hardware
/// panel. It's a header for VoiceOver.
struct Eyebrow: View {
    let text: Text

    init(_ title: LocalizedStringKey) {
        text = Text(title)
    }

    init(verbatim title: String) {
        text = Text(verbatim: title)
    }

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .font(TypeScale.label)
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(.textSecondary)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Surfaces

/// The surfaces that content sits on.
enum SurfaceStyle {
    /// An opaque card on the canvas.
    case card
    /// A translucent module on dark glass, for the menu bar panel; opaque with Reduce
    /// Transparency.
    case glass
}

extension View {
    /// Places the view on one of Lumen's surfaces: a fill, a hairline border and a faint
    /// highlight along the top edge, as if lit from above.
    func surface(_ style: SurfaceStyle = .card, cornerRadius: CGFloat = Radius.card) -> some View {
        modifier(Surface(style: style, cornerRadius: cornerRadius))
    }

    /// Groups content on a padded card.
    func card(padding: CGFloat = Spacing.large, cornerRadius: CGFloat = Radius.card) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(.card, cornerRadius: cornerRadius)
    }
}

private struct Surface: ViewModifier {
    let style: SurfaceStyle
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .containerShape(shape)
            .background(fill, in: shape)
            .overlay { Hairline(shape: shape) }
    }

    private var fill: AnyShapeStyle {
        switch style {
        case .card: AnyShapeStyle(.surface)
        case .glass:
            reduceTransparency ? AnyShapeStyle(.surface) : AnyShapeStyle(Color.white.opacity(0.06))
        }
    }
}

/// A hairline border with a brighter top edge; Increase Contrast makes it solid.
struct Hairline<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased {
            shape.strokeBorder(.hairline, lineWidth: 1)
        } else {
            shape.strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.14), Color.hairline, Color.hairline.opacity(0.6)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        }
    }
}

// MARK: - Stage lighting

/// Pools of light on the dark canvas from the lights that are on: each casts a soft pool
/// of its color and brightness from above.
///
/// Increase Contrast dims the pools, so text keeps its contrast.
struct StageLighting: View {
    /// A light on the stage: its color and how bright it is, from 0 to 1.
    struct Source: Equatable {
        let color: Color
        let intensity: Double
    }

    let sources: [Source]
    /// Where the pools of light center, as a fraction of the height.
    var height: Double = 0.0

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let radius = max(size.width, 520) * (sources.count > 1 ? 0.55 : 0.75)
            ZStack {
                ForEach(Array(sources.prefix(4).enumerated()), id: \.offset) { index, source in
                    RadialGradient(
                        stops: [
                            .init(color: source.color.opacity(strength(source)), location: 0),
                            .init(color: source.color.opacity(strength(source) * 0.35), location: 0.45),
                            .init(color: source.color.opacity(0), location: 1),
                        ],
                        center: UnitPoint(x: position(of: index), y: height),
                        startRadius: 0, endRadius: radius
                    )
                }
            }
        }
        .ignoresSafeArea()
        .animation(Motion.change(reduceMotion: reduceMotion), value: sources)
        .accessibilityHidden(true)
    }

    private func strength(_ source: Source) -> Double {
        let scale = contrast == .increased ? 0.4 : 1
        return (0.08 + 0.16 * source.intensity) * scale
    }

    /// Spreads the pools across the top: one in the middle, several side by side.
    private func position(of index: Int) -> Double {
        let count = min(sources.count, 4)
        guard count > 1 else { return 0.5 }
        return 0.15 + 0.7 * Double(index) / Double(count - 1)
    }
}

// MARK: - Buttons

/// A capsule button: filled with the accent for the primary action, raised for others,
/// or red text for a destructive one.
struct PillButtonStyle: ButtonStyle {
    enum Kind {
        case primary, secondary, destructive
    }

    var kind: Kind = .secondary
    /// Whether the button fills the width it's offered.
    var isFullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        PillButton(configuration: configuration, kind: kind, isFullWidth: isFullWidth)
    }
}

private struct PillButton: View {
    let configuration: ButtonStyleConfiguration
    let kind: PillButtonStyle.Kind
    let isFullWidth: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        configuration.label
            .font(controlSize == .large ? TypeScale.headline : TypeScale.bodyEmphasized)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, controlSize == .large ? 20 : 14)
            .frame(minHeight: controlSize == .large ? 38 : 30)
            .frame(maxWidth: isFullWidth ? .infinity : nil)
            .background(background, in: .capsule)
            .overlay {
                if kind != .primary { Hairline(shape: Capsule()) }
            }
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : Opacity.disabled)
            .brightness(configuration.isPressed ? -0.08 : 0)
    }

    private var foreground: Color {
        switch kind {
        case .primary: .onAccent
        case .secondary: .textPrimary
        case .destructive: .danger
        }
    }

    private var background: Color {
        kind == .primary ? .accent : .surfaceRaised
    }
}

/// A round button with a symbol, for actions in a panel, such as the menu bar panel's
/// footer. Toolbar buttons use the system's Liquid Glass instead.
struct IconButtonStyle: ButtonStyle {
    var diameter: CGFloat = Layout.iconButton

    func makeBody(configuration: Configuration) -> some View {
        IconButton(configuration: configuration, diameter: diameter)
    }
}

private struct IconButton: View {
    let configuration: ButtonStyleConfiguration
    let diameter: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: diameter * 0.42, weight: .medium))
            .foregroundStyle(Color.textPrimary)
            .frame(width: diameter, height: diameter)
            .background(Color.surfaceRaised, in: .circle)
            .overlay { Hairline(shape: Circle()) }
            .contentShape(.circle)
            .opacity(isEnabled ? 1 : Opacity.disabled)
            .brightness(configuration.isPressed ? -0.1 : 0)
    }
}

// MARK: - Switch

/// A capsule switch whose knob slides over a track lit with a color while it's on.
///
/// As a toggle style it keeps the toggle's accessibility, and Space toggles it when it
/// has keyboard focus.
struct GlowSwitchStyle: ToggleStyle {
    var tint: Color = .accent

    func makeBody(configuration: Configuration) -> some View {
        GlowSwitch(configuration: configuration, tint: tint)
    }
}

private struct GlowSwitch: View {
    let configuration: ToggleStyleConfiguration
    let tint: Color

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var size: CGSize {
        controlSize == .small || controlSize == .mini ? CGSize(width: 36, height: 22) : CGSize(width: 46, height: 28)
    }

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.surfaceRaised))
                    .overlay {
                        if !configuration.isOn { Hairline(shape: Capsule()) }
                    }
                    .shadow(color: configuration.isOn ? tint.opacity(0.45) : .clear, radius: 8)
                Circle()
                    .fill(configuration.isOn ? Color.white : Color.textSecondary)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                    .padding(3)
            }
            .frame(width: size.width, height: size.height)
            .animation(Motion.power(reduceMotion: reduceMotion), value: configuration.isOn)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : Opacity.disabled)
        .accessibilityRepresentation(of: configuration)
    }
}

extension View {
    /// Presents a custom-drawn toggle to assistive technologies as a standard toggle, titled
    /// with the toggle's label.
    ///
    /// The checkbox style puts the label in the control's title on macOS; the switch style
    /// shows it as a separate text, which would leave the control itself untitled.
    func accessibilityRepresentation(of configuration: ToggleStyleConfiguration) -> some View {
        accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.checkbox)
        }
    }
}

// MARK: - Fields

extension View {
    /// Draws a text field as a recessed well, for use with the plain text field style.
    func fieldWell() -> some View {
        textFieldStyle(.plain)
            .font(TypeScale.body)
            .padding(.horizontal, Spacing.small)
            .frame(minHeight: Layout.fieldHeight)
            .background(.recess, in: fieldWellShape)
            .overlay { fieldWellShape.stroke(.hairline, lineWidth: 1) }
    }
}

/// A field's well: concentric with the card it sits on, never tighter than a control.
private let fieldWellShape = ConcentricRectangle(corners: .concentric(minimum: .fixed(Radius.control)), isUniform: true)

/// The label of a menu drawn as a raised capsule with a chevron, for choices on cards.
struct MenuPill<Label: View>: View {
    @ViewBuilder let label: Label

    var body: some View {
        HStack(spacing: Spacing.xxSmall) {
            label
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(TypeScale.chevron)
                .foregroundStyle(.textTertiary)
        }
        .font(TypeScale.bodyEmphasized)
        .foregroundStyle(.textPrimary)
        .padding(.horizontal, Spacing.small)
        .frame(minHeight: Layout.iconButton)
        .background(.surfaceRaised, in: .capsule)
        .overlay { Hairline(shape: Capsule()) }
        .contentShape(.capsule)
    }
}

// MARK: - Status

/// A small dot that shows a status by color, with a symbol so color isn't the only cue.
struct StatusDot: View {
    enum Status {
        case positive, caution
    }

    let status: Status

    var body: some View {
        Image(systemName: symbol)
            .font(TypeScale.statusGlyph)
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.6), radius: 4)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch status {
        case .positive: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .positive: .positive
        case .caution: .caution
        }
    }
}
