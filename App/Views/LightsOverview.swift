import LumenKit
import SwiftUI

/// An overview of every light, or of the lights in one room: a stage lit by the lights
/// that are on, a switch and scenes for all of them, and a tile for each light.
struct LightsOverview: View {
    @Environment(MatterStack.self) private var stack

    /// The room to show, or `nil` for every light.
    var room: String?

    private var lights: [LightAccessory] {
        room.map(stack.lights(in:)) ?? stack.lights
    }

    private var anyOn: Bool { lights.contains(where: \.isOn) }

    private var title: Text {
        room.map { Text(verbatim: $0) } ?? Text("All Lights")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xLarge) {
                header

                VStack(alignment: .leading, spacing: Spacing.small) {
                    Eyebrow(Text(scenesTitle))
                    SceneGrid(capabilities: stack.capabilities(in: room)) { scene in
                        await stack.applyToAll(scene, room: room)
                    }
                    .accessibilityLabel(Text(scenesTitle))
                }

                VStack(alignment: .leading, spacing: Spacing.small) {
                    Eyebrow("Lights")
                    LazyVGrid(
                        columns: [
                            GridItem(
                                .adaptive(minimum: Layout.lightTileMinimumWidth, maximum: Layout.lightTileMaximumWidth),
                                spacing: Spacing.small)
                        ],
                        spacing: Spacing.small
                    ) {
                        ForEach(lights) { light in
                            LightTile(light: light)
                        }
                    }
                    .accessibilityLabel(Text("Lights"))
                }
            }
            .padding(.horizontal, Layout.pageMargin)
            .padding(.top, Spacing.small)
            .padding(.bottom, Layout.pageMargin)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background {
            StageLighting(sources: lights.stageSources)
                .backgroundExtensionEffect()
        }
        .navigationTitle(title)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Eyebrow(Text(summary))
                    .contentTransition(.numericText())
                title
                    .font(TypeScale.display)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Toggle(
                isOn: Binding(
                    get: { anyOn },
                    set: { on in Task { await stack.setAll(on: on, room: room) } }
                )
            ) {
                title
            }
            .toggleStyle(GlowSwitchStyle(tint: lights.first(where: \.isOn)?.glowColor ?? .accent))
            .help(anyOn ? Text("Turn Off") : Text("Turn On"))
            .padding(.bottom, Spacing.xSmall)
        }
    }

    private var scenesTitle: LocalizedStringResource {
        room == nil ? "Scenes for All" : "Scenes for Room"
    }

    private var summary: String {
        String(localized: lights.onSummary)
    }
}

@MainActor
extension [LightAccessory] {
    /// The lights that are on, as sources of light on the stage.
    var stageSources: [StageLighting.Source] {
        filter { $0.isOn && $0.isReachable }.map { .init(color: $0.glowColor, intensity: $0.brightness) }
    }
}

/// A tile for one light, lit from its orb with its color and brightness while it's on.
///
/// Clicking the tile shows the light's controls; the orb turns it on or off.
private struct LightTile: View {
    @Environment(AppState.self) private var appState
    let light: LightAccessory

    private static let padding: CGFloat = Spacing.medium

    var body: some View {
        Button {
            appState.selection = .light(light.id)
        } label: {
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Spacer(minLength: Layout.tileOrb + Spacing.medium)
                Text(light.name)
                    .font(TypeScale.headline)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                HStack(spacing: Spacing.xxSmall) {
                    Text(light.statusText)
                        .font(TypeScale.readout)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                    if let room = light.room, appState.selection == .all {
                        Text(verbatim: "· \(room)")
                            .font(TypeScale.callout)
                            .foregroundStyle(.textTertiary)
                            .lineLimit(1)
                    }
                }
                LevelMeter(level: light.isOn && light.isReachable ? light.brightness : 0, color: light.glowColor)
                    .padding(.top, Spacing.xSmall)
            }
            .padding(Self.padding)
            .frame(minHeight: Layout.lightTileMinimumHeight, alignment: .topLeading)
        }
        .buttonStyle(
            TileButtonStyle(
                tint: light.isOn && light.isReachable ? light.glowColor : nil, intensity: light.brightness)
        )
        .accessibilityLabel(light.name)
        .accessibilityValue(light.statusText)
        .accessibilityHint("Shows the light’s controls")
        .overlay(alignment: .topLeading) {
            LightPowerButton(light: light, diameter: Layout.tileOrb)
                .padding(Self.padding)
        }
        .overlay(alignment: .topTrailing) {
            if !light.isReachable {
                StatusDot(status: .caution)
                    .padding(Self.padding)
            }
        }
        .contextMenu { LightContextMenu(light: light) }
    }
}

/// A thin meter that shows a light's brightness in its color; decorative, since the
/// status text says the same.
private struct LevelMeter: View {
    let level: Double
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.08))
                Capsule()
                    .fill(color)
                    .frame(width: proxy.size.width * level)
                    .shadow(color: color.opacity(0.6), radius: Halo.small)
            }
        }
        .frame(height: Layout.meterHeight)
        .animation(Motion.change(reduceMotion: reduceMotion), value: level)
        .accessibilityHidden(true)
    }
}
