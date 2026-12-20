import LumenKit
import SwiftUI

/// Quick controls in the menu bar extra: the system's panel material, lit faintly by
/// the lights that are on, with a module for each light.
///
/// Everything here is also in the main window, as the Human Interface Guidelines
/// require for menu bar extras.
struct MenuBarContent: View {
    @Environment(MatterStack.self) private var stack
    @Environment(SoftwareUpdater.self) private var updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            header

            if stack.lights.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    EmptyMenuBarContent(openMainWindow: openMainWindow)
                }
                .card(padding: Spacing.medium, cornerRadius: Radius.module)
            } else {
                ForEach(stack.roomSections) { section in
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        if !stack.rooms.isEmpty {
                            if let room = section.room {
                                Eyebrow(verbatim: room)
                            } else {
                                Eyebrow("Other Lights")
                            }
                        }
                        ForEach(section.lights) { light in
                            MenuBarLightModule(light: light)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    Eyebrow("Scenes for All")
                    HStack(spacing: Spacing.xSmall) {
                        ForEach(LightScene.all(for: stack.capabilities())) { scene in
                            SceneChip(scene: scene) { await stack.applyToAll(scene) }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
            }

            if let version = updater.pendingVersion {
                PendingUpdateBanner(updater: updater, version: version)
            }

            footer
        }
        .padding(Spacing.medium)
        .frame(width: Layout.menuBarPanelWidth)
        .background {
            // The panel keeps the system material, which handles Reduce Transparency;
            // the lights that are on only tint it.
            StageLighting(sources: stack.lights.stageSources, height: 0)
                .opacity(0.6)
                .blendMode(.screen)
        }
    }

    private var header: some View {
        HStack(spacing: Spacing.xSmall) {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .font(TypeScale.label)
                .foregroundStyle(Color.accent)
                .shadow(color: .accent, radius: stack.anyOn ? 5 : 0)
                .accessibilityHidden(true)
            Text("Lumen")
                .font(TypeScale.panelTitle)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if !stack.lights.isEmpty {
                Text(verbatim: stack.lights.onCountText)
                    .font(TypeScale.readout)
                    .foregroundStyle(.textTertiary)
                    .accessibilityHidden(true)
            }
            if stack.isDemo {
                Text("Sample Lights")
                    .font(TypeScale.callout)
                    .foregroundStyle(.textTertiary)
                    .lineLimit(1)
            }
            Spacer()
            if !stack.lights.isEmpty {
                Toggle(
                    "All Lights",
                    isOn: Binding(
                        get: { stack.anyOn },
                        set: { on in Task { await stack.setAll(on: on) } }
                    )
                )
                .toggleStyle(GlowSwitchStyle(tint: stack.lights.first(where: \.isOn)?.glowColor ?? .accent))
                .controlSize(.small)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: Spacing.xSmall) {
            Button("Open Lumen", action: openMainWindow)
                .buttonStyle(PillButtonStyle())
            Spacer()
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(IconButtonStyle())
            .help("Settings")
            Button("Quit Lumen", systemImage: "power") {
                NSApp.terminate(nil)
            }
            .buttonStyle(IconButtonStyle())
            .help("Quit Lumen")
        }
        .padding(.top, Spacing.small)
        .overlay(alignment: .top) {
            Rectangle().fill(.hairline).frame(height: 1)
        }
    }

    private func openMainWindow() {
        openWindow(id: WindowID.main)
        NSApp.activate()
    }
}

/// What the menu bar extra shows before there are lights to control.
private struct EmptyMenuBarContent: View {
    @Environment(MatterStack.self) private var stack
    @Environment(AppState.self) private var appState
    let openMainWindow: () -> Void

    var body: some View {
        switch stack.status {
        case .idle, .starting:
            HStack(spacing: Spacing.xSmall) {
                ProgressView().controlSize(.small)
                Text("Starting controller…")
                    .foregroundStyle(.textSecondary)
            }
        case .failed:
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
                StatusDot(status: .caution)
                Text("Controller Failed to Start")
                    .font(TypeScale.bodyEmphasized)
                    .foregroundStyle(.textPrimary)
            }
            Text("Open Lumen to see what went wrong.")
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
        case .ready:
            Text("No lights yet.")
                .font(TypeScale.callout)
                .foregroundStyle(.textSecondary)
            Button("Add Light…") {
                openMainWindow()
                appState.addLight(using: stack)
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .disabled(appState.isRunningSystemSetup)
        }
    }
}

/// A module for one light: its orb, name and state, and its sliders while it's on.
private struct MenuBarLightModule: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let light: LightAccessory

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(spacing: Spacing.small) {
                LightPowerButton(light: light, diameter: Layout.menuBarOrb)
                VStack(alignment: .leading, spacing: Spacing.xxxSmall) {
                    Text(light.name)
                        .font(TypeScale.bodyEmphasized)
                        .foregroundStyle(.textPrimary)
                        .lineLimit(1)
                    Text(light.statusText)
                        .font(TypeScale.readout)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if light.isOn && light.isReachable && !light.capabilities.isEmpty {
                Group {
                    LightAdjustments(light: light, showsTitles: false, isCompact: true)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .controlSize(.small)
        .padding(Spacing.small)
        .surface(.glass, cornerRadius: Radius.module)
        .animation(Motion.power(reduceMotion: reduceMotion), value: light.isOn)
    }
}

/// A round button that applies a scene to every light, lit with the scene's light.
private struct SceneChip: View {
    let scene: LightScene
    let apply: () async -> Void

    var body: some View {
        Button {
            Task { await apply() }
        } label: {
            Label {
                Text(scene.title)
            } icon: {
                Image(systemName: scene.symbol)
                    .foregroundStyle(scene.tint)
                    .shadow(color: scene.glow.opacity(0.7), radius: Halo.medium)
            }
            .labelStyle(.iconOnly)
            .font(TypeScale.smallGlyph)
            .frame(maxWidth: .infinity, minHeight: Layout.chipHeight)
        }
        .buttonStyle(TileButtonStyle(tint: scene.glow, intensity: scene.brightness * 0.5, cornerRadius: Radius.control))
        .help(Text(scene.title))
    }
}

#if DEBUG
    #Preview("Demo lights") {
        let stack = MatterStack.demo()
        MenuBarContent()
            .environment(stack)
            .environment(AppState())
            .environment(SoftwareUpdater(stack: stack))
            .preferredColorScheme(.dark)
    }
#endif
