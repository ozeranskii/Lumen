import AppKit
import LumenKit
import SwiftUI

/// Lumen with sample lights instead of the person's, so anyone can try Lumen without
/// Matter lights, and for screenshots and UI tests.
///
/// The sample lights are made up and run on simulated connections (``DemoHome``): Lumen
/// starts no Matter controller, so it doesn't reach the person's fabric, keychain items or
/// lights, look up firmware in the Matter registry, or browse the network. Their order,
/// rooms and settings live in a user defaults domain of their own, cleared at each launch.
///
/// Lumen picks its lights as it launches, so switching relaunches the app: Explore with
/// Sample Lights opens a new instance with the `-LumenDemo YES` launch argument and quits
/// this one, and Exit Sample Lights opens one without it. A launch argument lands in the
/// user defaults' argument domain, which isn't saved, so sample lights end when Lumen quits
/// and the next launch shows the person's lights again.
enum DemoMode {
    /// The launch argument, and user defaults key, that turns on the sample lights.
    static let key = "LumenDemo"

    /// A Boolean value that indicates whether this launch shows the sample lights.
    static let isEnabled = UserDefaults.standard.bool(forKey: key)

    #if DEBUG
        /// Whether demo mode also shows the menu bar panel in a window of its own, for
        /// screenshots: the `-LumenMenuBarPanel YES` launch argument. A crowded menu bar can
        /// hide the status item, and the system draws status items outside the app.
        static let showsMenuBarPanel = isEnabled && UserDefaults.standard.bool(forKey: "LumenMenuBarPanel")

        /// Whether demo mode applies its scenes to every light in turn, for the website's
        /// recording: the `-LumenDemoTour YES` launch argument.
        static let takesTour = isEnabled && UserDefaults.standard.bool(forKey: "LumenDemoTour")

        /// The scenes the tour applies, one every ``tourInterval``. Once the first one is
        /// applied, the lights repeat every `tourScenes.count × tourInterval`, so a
        /// recording of exactly that length loops without a seam wherever it starts.
        static let tourScenes: [LightScene.Preset] = [.relax, .sunset, .ocean, .forest, .read]

        /// How long the tour shows each scene.
        static let tourInterval = Duration.seconds(3)

        /// A screen that demo mode opens at launch, for screenshots: the
        /// `-LumenDemoScreen` launch argument, named as `just screenshot` names its captures.
        enum Screen: String {
            /// All lights.
            case overview
            /// The first color light that responds: Hallway.
            case light
            /// The first tunable white light: Desk Lamp.
            case lamp
            /// The color light's diagnostics, over its light settings.
            case diagnostics
            /// The add light sheet, over all lights.
            case addLight = "add-light"
        }

        /// The screen this launch opens, if any.
        static let screen =
            isEnabled ? UserDefaults.standard.string(forKey: "LumenDemoScreen").flatMap(Screen.init) : nil

        /// Opens ``screen``. The launch argument `-showsLightInspector` shows or hides the
        /// light settings, without changing the setting.
        @MainActor
        static func open(_ screen: Screen, in appState: AppState, of stack: MatterStack) {
            let light: LightAccessory? =
                switch screen {
                case .overview, .addLight: nil
                case .light, .diagnostics:
                    stack.lights.first { $0.isReachable && $0.capabilities.contains(.hueSaturation) }
                case .lamp:
                    stack.lights.first {
                        $0.capabilities.contains(.colorTemperature) && !$0.capabilities.contains(.hueSaturation)
                    }
                }
            if let light { appState.selection = .light(light.id) }
            appState.isEnteringSetupCode = screen == .addLight
        }

        /// Applies ``tourScenes`` to every light in turn until Lumen quits.
        @MainActor
        static func takeTour(of stack: MatterStack) async {
            while !Task.isCancelled {
                for preset in tourScenes {
                    try? await Task.sleep(for: tourInterval)
                    await stack.applyToAll(LightScene(preset))
                }
            }
        }
    #endif

    /// Whether windows open where they were: not for the tour or a screenshot, so their
    /// window always opens at ``windowSize``.
    static var restoresWindows: Bool {
        #if DEBUG
            if takesTour || screen != nil { return false }
        #endif
        return true
    }

    /// The main window's first size: larger for the tour, so its recording shows every
    /// sample light, and for screenshots, so the overview fits without scrolling.
    static var windowSize: CGSize {
        #if DEBUG
            if takesTour { return CGSize(width: 1180, height: 860) }
            if screen != nil { return CGSize(width: 1320, height: 860) }
        #endif
        return CGSize(width: 1000, height: 660)
    }

    /// Whether a light's settings open with its diagnostics shown: for the
    /// diagnostics screenshot only.
    static var opensDiagnostics: Bool {
        #if DEBUG
            return screen == .diagnostics
        #else
            return false
        #endif
    }

    @MainActor
    static func stack() -> MatterStack { isEnabled ? .demo() : MatterStack() }

    @MainActor
    static func borderRouterBrowser() -> ThreadBorderRouterBrowser {
        isEnabled ? .demo(networkName: DemoHome.threadNetworkName) : ThreadBorderRouterBrowser()
    }

    /// Shows the sample lights in widgets and controls, in a store of their own, for as
    /// long as Lumen shows them; see ``DemoWidgets``.
    @MainActor
    static func showLightsInWidgets(of stack: MatterStack) async {
        let demo = DemoWidgets()
        let store = demo.begin()
        await withDiscardingTaskGroup { group in
            group.addTask { await demo.keepActive() }
            group.addTask { await WidgetSync.keepSnapshotsCurrent(of: stack, in: store) }
        }
    }

    /// Ends a widget demo, so widgets and controls show the person's lights again.
    @MainActor
    static func endWidgets() {
        if DemoWidgets().end() { WidgetSync.reload() }
    }

    // MARK: - Switching

    /// Relaunches Lumen with the sample lights, or with the person's lights when
    /// `showingSampleLights` is `false`.
    ///
    /// The new instance starts before this one quits, which is safe: an instance with
    /// sample lights runs no Matter controller, so the two never share the fabric. If the
    /// new instance can't open, this one keeps running and reports the error. A firmware
    /// update under way is asked about first, before the new instance starts.
    @MainActor
    static func relaunch(showingSampleLights: Bool, from stack: MatterStack) {
        guard FirmwareQuitGuard.allows(.relaunch, stack: stack) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = showingSampleLights ? ["-\(key)", "YES"] : []
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    NSAlert(error: error).runModal()
                } else {
                    FirmwareQuitGuard.hasConfirmed = true
                    NSApp.terminate(nil)
                }
            }
        }
    }
}

#if DEBUG
    /// Opens demo mode's menu bar panel window when the launch argument asks for it.
    struct MenuBarPanelPresenter: ViewModifier {
        @Environment(\.openWindow) private var openWindow

        func body(content: Content) -> some View {
            content.task {
                if DemoMode.showsMenuBarPanel { openWindow(id: WindowID.menuBarPanel) }
            }
        }
    }
#endif
