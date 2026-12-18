import LumenKit
import SwiftUI

/// Lumen with made-up lights instead of the person's, for screenshots and demos.
///
/// Debug builds turn it on with the `-LumenDemo YES` launch argument, which lands in the
/// user defaults' argument domain. Release builds don't contain it.
enum DemoMode {
    #if DEBUG
        static let isEnabled = UserDefaults.standard.bool(forKey: "LumenDemo")

        /// Whether demo mode also shows the menu bar panel in a window of its own, for
        /// screenshots: the `-LumenMenuBarPanel YES` launch argument. A crowded menu bar can
        /// hide the status item, and the system draws status items outside the app.
        static let showsMenuBarPanel = isEnabled && UserDefaults.standard.bool(forKey: "LumenMenuBarPanel")

        @MainActor
        static func stack() -> MatterStack { .demo() }

        @MainActor
        static func borderRouterBrowser() -> ThreadBorderRouterBrowser {
            isEnabled ? .demo(networkName: DemoHome.threadNetworkName) : ThreadBorderRouterBrowser()
        }

        /// Shows the demo's lights in this build's widgets and controls, in a store of their
        /// own, until the demo quits or ``DemoWidgets/duration`` passes.
        @MainActor
        static func showLightsInWidgets(of stack: MatterStack) async {
            await WidgetSync.keepSnapshotsCurrent(of: stack, in: DemoWidgets().begin())
        }

        /// Ends a widget demo, so widgets and controls show the person's lights again.
        @MainActor
        static func endWidgets() {
            if DemoWidgets().end() { WidgetSync.reload() }
        }
    #else
        static let isEnabled = false

        @MainActor
        static func stack() -> MatterStack { MatterStack() }

        @MainActor
        static func borderRouterBrowser() -> ThreadBorderRouterBrowser { ThreadBorderRouterBrowser() }

        @MainActor
        static func showLightsInWidgets(of stack: MatterStack) async {}

        @MainActor
        static func endWidgets() {}
    #endif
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
