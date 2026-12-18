import LumenKit
import SwiftUI

/// Interface state that the window, the menu bar extra and the menu commands share.
@MainActor
@Observable
final class AppState {
    var selection: SidebarItem? = .all
    /// A Boolean value that indicates whether the setup-code sheet (Matter Multi-Admin) is shown.
    var isEnteringSetupCode = false
    private(set) var isRunningSystemSetup = false
    /// The message of the last system setup failure, shown in an alert.
    var setupError: String?
    /// The light to put in a room that the person is about to name.
    var lightAwaitingNewRoom: LightAccessory?
    /// The light that the person asked to remove, awaiting confirmation.
    var lightPendingRemoval: LightAccessory?

    /// Adds a light with the system's Matter setup flow, or shows the setup-code sheet
    /// where that flow isn't available.
    func addLight(using stack: MatterStack) {
        guard stack.supportsSystemSetup else {
            isEnteringSetupCode = true
            return
        }
        guard !isRunningSystemSetup else { return }
        isRunningSystemSetup = true
        Task {
            defer { isRunningSystemSetup = false }
            do {
                if let added = try await stack.addLightWithSystemSetup() {
                    selection = .light(added.id)
                }
            } catch let error where error.isCancellation {
                // Cancelling the system sheet isn't an error.
            } catch {
                setupError = error.localizedDescription
            }
        }
    }
}

extension Error {
    /// A Boolean value that indicates whether the error means the person or the task cancelled.
    fileprivate var isCancellation: Bool {
        self is CancellationError || (self as? CocoaError)?.code == .userCancelled
    }
}

enum SidebarItem: Hashable {
    case all
    case room(String)
    case light(LightID)
}

enum WindowID {
    static let main = "main"
    #if DEBUG
        static let menuBarPanel = "menu-bar-panel"
    #endif
}

enum SettingsKey {
    static let showMenuBarExtra = "showMenuBarExtra"
    static let showInDock = "showInDock"
    static let reportedShortcutParameters = "reportedShortcutParameters"
    static let showsLightInspector = "showsLightInspector"
}

/// The value of each app setting until the person changes it.
///
/// ``register()`` makes these the defaults of `UserDefaults.standard`; the `@AppStorage`
/// properties use the same values, so both agree.
enum SettingsDefault {
    static let showMenuBarExtra = true
    static let showInDock = true
    static let showsLightInspector = false

    /// Registers the defaults, before anything reads the settings.
    static func register() {
        UserDefaults.standard.register(defaults: [
            SettingsKey.showMenuBarExtra: showMenuBarExtra,
            SettingsKey.showInDock: showInDock,
            SettingsKey.showsLightInspector: showsLightInspector,
        ])
    }
}
