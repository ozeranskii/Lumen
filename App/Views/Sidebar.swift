import LumenKit
import SwiftUI

/// Lumen's navigation: All Lights, each room and each light, in the system sidebar.
///
/// The sidebar floats on Liquid Glass above the stage, which extends beneath it. As a
/// list it gets keyboard navigation, type-select and selection in the person's accent
/// color from the system; lights reorder by dragging and keep their context menus.
struct Sidebar: View {
    @Environment(MatterStack.self) private var stack
    @Environment(AppState.self) private var appState
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Label("All Lights", systemImage: "square.grid.2x2")
                .badge(stack.lights.isEmpty ? nil : count(of: stack.lights))
                .accessibilityValue(summary(of: stack.lights))
                .tag(SidebarItem.all)

            if !stack.rooms.isEmpty {
                Section("Rooms") {
                    ForEach(stack.rooms, id: \.self) { room in
                        let lights = stack.lights(in: room)
                        Label {
                            Text(verbatim: room)
                        } icon: {
                            RoomGlyph(lights: lights)
                        }
                        .badge(count(of: lights))
                        .accessibilityValue(summary(of: lights))
                        .tag(SidebarItem.room(room))
                    }
                }
            }

            if !stack.lights.isEmpty {
                Section("Lights") {
                    ForEach(stack.lights) { light in
                        LightSidebarRow(light: light)
                            .tag(SidebarItem.light(light.id))
                    }
                    .onMove { stack.moveLights(fromOffsets: $0, toOffset: $1) }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(
            min: Layout.sidebarMinimumWidth, ideal: Layout.sidebarWidth, max: Layout.sidebarMaximumWidth
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Group {
                if stack.isDemo {
                    SampleLightsStatus()
                } else {
                    ControllerStatus()
                }
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar {
            ToolbarItem {
                Button("Add Light", systemImage: "plus") { appState.addLight(using: stack) }
                    .buttonStyle(.glassProminent)
                    .help("Add a light")
                    .disabled(stack.status != .ready || appState.isRunningSystemSetup)
                    .contextMenu {
                        Button("Add Light…") { appState.addLight(using: stack) }
                        Button("Add Light from Another App…") { appState.isEnteringSetupCode = true }
                    }
            }
        }
    }

    /// The number of lights that are on, such as "2/3".
    private func count(of lights: [LightAccessory]) -> Text {
        Text(verbatim: lights.onCountText)
    }

    /// The number of lights that are on, for VoiceOver, such as "2 of 3 on".
    private func summary(of lights: [LightAccessory]) -> Text {
        Text(lights.onSummary)
    }
}

// MARK: - Rows

/// A light's row: its glowing dot, name and brightness.
private struct LightSidebarRow: View {
    let light: LightAccessory

    var body: some View {
        Label {
            Text(light.name)
        } icon: {
            LightDot(light: light)
        }
        .badge(Text(shortStatus))
        .accessibilityValue(light.statusText)
        .accessibilityAction(named: light.isOn ? Text("Turn Off") : Text("Turn On")) {
            guard light.isReachable else { return }
            Task { await light.toggle() }
        }
        .contextMenu { LightContextMenu(light: light) }
    }

    /// The light's state in a few characters: its brightness, On or Off.
    private var shortStatus: String {
        guard light.isReachable else { return "—" }
        guard light.isOn else { return String(localized: "Off") }
        guard light.capabilities.contains(.brightness) else { return String(localized: "On") }
        return light.brightness.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// A small dot lit with a light's color while it's on, a ring while it's off, and a
/// warning symbol while it doesn't respond, so color isn't the only cue.
struct LightDot: View {
    let light: LightAccessory

    var body: some View {
        Group {
            if !light.isReachable {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.caution)
            } else if light.isOn {
                Image(systemName: "circle.fill")
                    .foregroundStyle(light.glowColor)
                    .shadow(color: light.glowColor.opacity(0.4 + 0.5 * light.brightness), radius: Halo.small)
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(.textTertiary)
            }
        }
        .imageScale(.small)
        .accessibilityHidden(true)
    }
}

/// A room's glyph: lit with its first light that's on.
private struct RoomGlyph: View {
    let lights: [LightAccessory]

    var body: some View {
        let lit = lights.first { $0.isOn && $0.isReachable }
        Image(systemName: "square.split.bottomrightquarter")
            .foregroundStyle(lit.map(\.lightTint) ?? .textTertiary)
            .accessibilityHidden(true)
    }
}

/// The Matter controller's state, as a lit dot and a label.
private struct ControllerStatus: View {
    @Environment(MatterStack.self) private var stack

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .font(TypeScale.label)
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.8), radius: Halo.small)
            Eyebrow("Matter")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Matter controller")
        .accessibilityValue(state)
        .help(state)
    }

    private var color: Color {
        switch stack.status {
        case .ready: .positive
        case .failed: .danger
        case .idle, .starting: .textTertiary
        }
    }

    private var state: Text {
        switch stack.status {
        case .ready: Text("Ready")
        case .failed: Text("Failed to Start")
        case .idle, .starting: Text("Starting…")
        }
    }
}
