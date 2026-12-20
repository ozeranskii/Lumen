/// The decisions behind Lumen's software updates, apart from Sparkle and AppKit so that
/// tests can check them; SoftwareUpdater applies them.
enum UpdatePolicy {
    /// Whether a build with this Info.plist updates itself: it names a feed and the public
    /// key that verifies it. A fork's build, without them, doesn't.
    static func updatesItself(info: [String: Any]) -> Bool {
        ["SUFeedURL", "SUPublicEDKey"].allSatisfy { (info[$0] as? String)?.isEmpty == false }
    }

    /// Whether Sparkle shows an update that a scheduled check found: only when it would do
    /// so in focus and Lumen is the active app. Otherwise the update waits as a reminder,
    /// so that Lumen doesn't come forward on its own, such as right after login.
    static func showsScheduledUpdate(inImmediateFocus immediateFocus: Bool, appIsActive: Bool) -> Bool {
        immediateFocus && appIsActive
    }

    /// The version that the update reminder shows for an update Sparkle is about to
    /// present: none when Sparkle shows the update itself.
    static func reminderVersion(for version: String, shownBySparkle: Bool) -> String? {
        shownBySparkle ? nil : version
    }

    /// When Lumen relaunches into an installed update.
    enum Relaunch: Equatable {
        /// Right away; `confirmed` is whether the person chose to stop firmware updates.
        case now(confirmed: Bool)
        /// Once the firmware updates under way finish.
        case afterFirmwareUpdates
    }

    /// Decides the relaunch: right away when no firmware update is under way, otherwise as
    /// the person chooses when `confirm` asks them, since quitting stops those updates.
    static func relaunch(firmwareUpdates: [String], confirm: () -> Bool) -> Relaunch {
        guard !firmwareUpdates.isEmpty else { return .now(confirmed: false) }
        return confirm() ? .now(confirmed: true) : .afterFirmwareUpdates
    }
}
