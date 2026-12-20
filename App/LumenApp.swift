import AppIntents
import LumenKit
import SwiftUI

@main
struct LumenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(SettingsKey.showMenuBarExtra) private var showMenuBarExtra = SettingsDefault.showMenuBarExtra

    var body: some Scene {
        // A single window: the app is a utility, and the menu bar extra covers quick
        // control while the window is closed.
        Window("Lumen", id: WindowID.main) {
            MainView()
                .environment(appDelegate.stack)
                .environment(appDelegate.appState)
                #if DEBUG
                    .modifier(MenuBarPanelPresenter())
                #endif
        }
        // A unified toolbar keeps the window controls centered in its strip; MainView
        // hides the toolbar's title and background so the content runs under it, and the
        // window's background drags it.
        .windowToolbarStyle(.unified)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(DemoMode.windowSize)
        .restorationBehavior(DemoMode.restoresWindows ? .automatic : .disabled)
        .commands {
            AppInfoCommands(stack: appDelegate.stack, updater: appDelegate.updater)
            SidebarCommands()
            LightCommands(stack: appDelegate.stack, appState: appDelegate.appState)
            LightSettingsCommands(appState: appDelegate.appState)
        }

        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuBarContent()
                .environment(appDelegate.stack)
                .environment(appDelegate.appState)
                .environment(appDelegate.updater)
        } label: {
            Label("Lumen", systemImage: appDelegate.stack.anyOn ? "lightbulb.2.fill" : "lightbulb.2")
        }
        .menuBarExtraStyle(.window)

        #if DEBUG
            // Demo mode's stand-in for the menu bar panel, for screenshots. Its title isn't
            // translated: `just screenshot` and the UI tests find the window by it.
            Window(Text(verbatim: "Menu Bar Panel"), id: WindowID.menuBarPanel) {
                MenuBarContent()
                    .environment(appDelegate.stack)
                    .environment(appDelegate.appState)
                    .environment(appDelegate.updater)
                    .background(.regularMaterial, in: .rect(cornerRadius: Radius.card))
            }
            .windowStyle(.plain)
            .windowResizability(.contentSize)
            .defaultLaunchBehavior(.suppressed)
        #endif

        Settings {
            SettingsView()
                .environment(appDelegate.stack)
                .environment(appDelegate.updater)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let stack = DemoMode.stack()
    let appState = AppState()
    /// Starts with Lumen, so that its scheduled checks run from launch.
    private(set) lazy var updater = SoftwareUpdater(stack: stack)

    override init() {
        SettingsDefault.register()
        super.init()
        // Intents and entity queries resolve `@Dependency var stack` through this registration.
        let stack = stack
        AppDependencyManager.shared.add(dependency: stack)
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Lumen is dark only: its lights glow on a dark stage. The app-wide appearance
        // keeps every window, sheet, alert and menu it presents in step, including the
        // menu bar extra's panel; a per-view color scheme wouldn't reach AppKit's alerts.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let showInDock = UserDefaults.standard.bool(forKey: SettingsKey.showInDock)
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        stack.start()
        _ = updater
        // The sample lights stay out of Siri's phrases and the person's snapshots.
        guard !DemoMode.isEnabled else {
            Task { await DemoMode.showLightsInWidgets(of: stack) }
            #if DEBUG
                if DemoMode.takesTour { Task { await DemoMode.takeTour(of: stack) } }
                if let screen = DemoMode.screen { DemoMode.open(screen, in: appState, of: stack) }
            #endif
            return
        }
        // Sample lights that didn't quit properly give the widgets back.
        DemoMode.endWidgets()
        Task { await keepShortcutParametersCurrent() }
        Task { await WidgetSync.keepSnapshotsCurrent(of: stack) }
    }

    /// Tells the system about new light and room names for App Shortcut phrases.
    ///
    /// `updateAppShortcutParameters()` is for changed parameters, so Lumen calls it only
    /// when the names differ from the ones it last reported, even across launches. Calling
    /// it on every launch fails on the first launch of a new build, before the system has
    /// indexed the app's App Shortcuts.
    private func keepShortcutParametersCurrent() async {
        let parameters = Observations { [stack] in stack.lights.map(\.name) + stack.rooms }
        let defaults = UserDefaults.standard
        var reported = defaults.stringArray(forKey: SettingsKey.reportedShortcutParameters)
        for await current in parameters where current != reported {
            LumenShortcuts.updateAppShortcutParameters()
            reported = current
            defaults.set(current, forKey: SettingsKey.reportedShortcutParameters)
        }
    }

    // The setup extension may have added lights while Lumen was in the background.
    func applicationDidBecomeActive(_ notification: Notification) {
        stack.reloadLights()
    }

    // Quitting stops a firmware update under way, so Lumen asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        FirmwareQuitGuard.hasConfirmed || FirmwareQuitGuard.allows(.quit, stack: stack)
            ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        stack.shutdown()
        if DemoMode.isEnabled { DemoMode.endWidgets() }
    }

    // Keep running with the window closed, so the menu bar extra stays available.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: Dock menu

    /// Returns commands for every light, so they're one click away in the Dock too, as
    /// the Human Interface Guidelines suggest for apps with a menu bar extra.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard !stack.lights.isEmpty else { return nil }
        let menu = NSMenu()
        menu.addItem(item(String(localized: "Turn All On"), action: #selector(turnAllOn)))
        menu.addItem(item(String(localized: "Turn All Off"), action: #selector(turnAllOff)))
        let scenes = NSMenu()
        for scene in LightScene.all(for: stack.capabilities()) {
            let sceneItem = item(String(localized: scene.title), action: #selector(applySceneToAll))
            sceneItem.image = NSImage(systemSymbolName: scene.symbol, accessibilityDescription: nil)
            sceneItem.representedObject = scene.preset.rawValue
            scenes.addItem(sceneItem)
        }
        let scenesItem = NSMenuItem(title: String(localized: "Scene for All"), action: nil, keyEquivalent: "")
        scenesItem.submenu = scenes
        menu.addItem(scenesItem)
        return menu
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func turnAllOn() {
        Task { await stack.setAll(on: true) }
    }

    @objc private func turnAllOff() {
        Task { await stack.setAll(on: false) }
    }

    @objc private func applySceneToAll(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
            let preset = LightScene.Preset(rawValue: rawValue)
        else { return }
        Task { await stack.applyToAll(LightScene(preset)) }
    }
}
