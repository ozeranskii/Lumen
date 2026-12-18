import LumenKit
import SwiftUI

/// The Add Light commands and the Light menu.
///
/// Every toolbar and context menu action also appears in the menu bar, with a keyboard
/// shortcut, as the Human Interface Guidelines require on macOS. The first commands act
/// on the sidebar's selection: a light, a room or All Lights.
struct LightCommands: Commands {
    let stack: MatterStack
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Add Light…") {
                openWindow(id: WindowID.main)
                appState.addLight(using: stack)
            }
            .keyboardShortcut("n")
            .disabled(stack.status != .ready || appState.isRunningSystemSetup)

            Button("Add Light from Another App…") {
                openWindow(id: WindowID.main)
                appState.isEnteringSetupCode = true
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(stack.status != .ready)
        }

        CommandMenu("Light") {
            Button(target.anyOn ? "Turn Off" : "Turn On") {
                Task { await target.setPower(!target.anyOn, using: stack) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!target.isReachable)

            Menu("Scene") {
                SceneMenuItems(capabilities: target.capabilities) { scene in await target.apply(scene, using: stack) }
            }
            .disabled(!target.isReachable || target.capabilities.isEmpty)

            Button("Identify Light") {
                if case .light(let light) = target { Task { await light.identify() } }
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(!target.canIdentify)

            Divider()

            Button("Turn All On") { Task { await stack.setAll(on: true) } }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(stack.lights.isEmpty)
            Button("Turn All Off") { Task { await stack.setAll(on: false) } }
                .keyboardShortcut(.return, modifiers: [.command, .shift, .option])
                .disabled(stack.lights.isEmpty)
            Menu("Scene for All") {
                SceneMenuItems(capabilities: stack.capabilities()) { scene in await stack.applyToAll(scene) }
            }
            .disabled(stack.capabilities().isEmpty)

            Divider()

            Button("Remove from Lumen…") {
                guard case .light(let light) = target else { return }
                // The confirmation belongs to the main window.
                openWindow(id: WindowID.main)
                appState.lightPendingRemoval = light
            }
            .disabled(!target.isSingleLight)
        }
    }

    private var target: CommandTarget {
        switch appState.selection {
        case .light(let id):
            stack.light(withID: id).map(CommandTarget.light) ?? .lights([], room: nil)
        case .room(let room) where stack.rooms.contains(room):
            .lights(stack.lights(in: room), room: room)
        case .all, .room, nil:
            .lights(stack.lights, room: nil)
        }
    }
}

/// The lights that the Light menu's commands act on.
@MainActor
private enum CommandTarget {
    case light(LightAccessory)
    /// The lights in a room, or every light when `room` is `nil`.
    case lights([LightAccessory], room: String?)

    var anyOn: Bool {
        switch self {
        case .light(let light): light.isOn
        case .lights(let lights, _): lights.contains(where: \.isOn)
        }
    }

    var isReachable: Bool {
        switch self {
        case .light(let light): light.isReachable
        case .lights(let lights, _): !lights.isEmpty
        }
    }

    var isSingleLight: Bool {
        if case .light = self { true } else { false }
    }

    /// A Boolean value that indicates whether the target is one reachable light that can
    /// blink to show where it is.
    var canIdentify: Bool {
        if case .light(let light) = self { light.isReachable && light.supportsIdentify } else { false }
    }

    /// What at least one of the lights can do.
    var capabilities: LightCapabilities {
        switch self {
        case .light(let light): light.capabilities
        case .lights(let lights, _): lights.capabilities
        }
    }

    func setPower(_ on: Bool, using stack: MatterStack) async {
        switch self {
        case .light(let light): await light.setPower(on)
        case .lights(_, let room): await stack.setAll(on: on, room: room)
        }
    }

    func apply(_ scene: LightScene, using stack: MatterStack) async {
        switch self {
        case .light(let light): await light.apply(scene)
        case .lights(_, let room): await stack.applyToAll(scene, room: room)
        }
    }
}

/// A menu item for each scene that suits the lights.
private struct SceneMenuItems: View {
    let capabilities: LightCapabilities
    let apply: (LightScene) async -> Void

    var body: some View {
        ForEach(LightScene.all(for: capabilities)) { scene in
            Button {
                Task { await apply(scene) }
            } label: {
                Label {
                    Text(scene.title)
                } icon: {
                    Image(systemName: scene.symbol)
                }
            }
        }
    }
}

/// The View menu command that shows or hides the light settings panel.
struct LightSettingsCommands: Commands {
    let appState: AppState
    @AppStorage(SettingsKey.showsLightInspector) private var showsSettings = SettingsDefault.showsLightInspector

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(showsSettings ? "Hide Light Settings" : "Show Light Settings") {
                showsSettings.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
            .disabled(!isLightSelected)
        }
    }

    private var isLightSelected: Bool {
        if case .light = appState.selection { true } else { false }
    }
}
