import AppKit
import LumenKit

/// Asks before Lumen quits or relaunches while a firmware update is under way.
///
/// Lumen is the device's OTA provider: it sends the image and answers the device until the
/// update is applied, so quitting stops the update. The device keeps running its current
/// firmware and can be updated again later. Updates of sample lights are simulated, so
/// they never stop Lumen.
@MainActor
enum FirmwareQuitGuard {
    /// What the person is about to do, which names the alert's button.
    enum Action {
        case quit
        case relaunch
    }

    /// Whether the person already chose to stop the updates, so quitting doesn't ask again.
    static var hasConfirmed = false

    /// Returns whether Lumen may go ahead, asking first if a firmware update is under way.
    static func allows(_ action: Action, stack: MatterStack) -> Bool {
        let devices = stack.isDemo ? [] : stack.devicesUpdatingFirmware
        guard !devices.isEmpty else { return true }

        // Lumen may be running from the menu bar only, so it comes forward to ask.
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Stop updating \(devices.formatted())?")
        alert.informativeText = String(
            localized: """
                Lumen sends the new firmware to the device, so the update stops if Lumen \
                quits. The device keeps its current firmware, and you can update it again later.
                """)
        // The safe choice is the default one, as the Human Interface Guidelines advise.
        alert.addButton(withTitle: String(localized: "Keep Updating"))
        let stop = alert.addButton(
            withTitle: action == .quit ? String(localized: "Quit Anyway") : String(localized: "Relaunch Anyway"))
        stop.hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}
