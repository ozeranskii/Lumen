import AppKit
import LumenKit
import Observation

#if canImport(Sparkle)
    @preconcurrency import Sparkle
#endif

/// Keeps Lumen up to date outside the Mac App Store, with Sparkle.
///
/// Sparkle reads the appcast that each release publishes on GitHub, checks the EdDSA
/// signature of the feed and of the update, which is the same notarized disk image as the
/// release's, and installs it through its sandboxed installer service. Sparkle's own
/// windows show the release notes and the progress, and its first scheduled check asks the
/// person whether to check automatically, as its documentation recommends; Settings and
/// the Lumen menu offer the rest.
///
/// Lumen can run from the menu bar alone, so an update found by a scheduled check while
/// Lumen is in the background doesn't take focus. It waits as a gentle reminder in the menu
/// bar panel and the Lumen menu, as Sparkle's documentation suggests for such apps, until
/// the person opens it.
///
/// The Mac App Store build has no Sparkle, because the App Store updates it, and a build
/// without a feed or a public key, such as a fork's, doesn't update itself either; neither
/// do the sample lights, which are for exploring and screenshots. Their update controls
/// stay hidden.
@MainActor
@Observable
final class SoftwareUpdater: NSObject {
    /// Whether this build updates itself; the update controls show only when it does.
    let isAvailable: Bool

    /// Whether the person can check for updates now, which is false while a check or an
    /// update is under way.
    private(set) var canCheckForUpdates = false

    /// The version of an update that a scheduled check found and that waits for the
    /// person's attention.
    private(set) var pendingVersion: String?

    /// When Lumen last checked for updates.
    private(set) var lastCheckDate: Date?

    #if canImport(Sparkle)
        /// Whether Lumen checks for updates once a day.
        var checksAutomatically: Bool {
            get {
                access(keyPath: \.checksAutomatically)
                return controller?.updater.automaticallyChecksForUpdates ?? false
            }
            set {
                withMutation(keyPath: \.checksAutomatically) {
                    controller?.updater.automaticallyChecksForUpdates = newValue
                }
            }
        }

        /// Whether Lumen downloads updates and installs them when it quits, without asking.
        var installsAutomatically: Bool {
            get {
                access(keyPath: \.installsAutomatically)
                return controller?.updater.automaticallyDownloadsUpdates ?? false
            }
            set {
                withMutation(keyPath: \.installsAutomatically) {
                    controller?.updater.automaticallyDownloadsUpdates = newValue
                }
            }
        }

        @ObservationIgnored private var controller: SPUStandardUpdaterController?
        @ObservationIgnored private var observations: [NSKeyValueObservation] = []
        /// Sparkle's go-ahead for a relaunch that waits for firmware updates to finish.
        @ObservationIgnored private var postponedRelaunch: (() -> Void)?
    #else
        /// Always false: the Mac App Store build gets its updates from the App Store, and
        /// its Settings show no update controls.
        var checksAutomatically: Bool {
            get { false }
            set {}
        }
        /// Always false: the Mac App Store build gets its updates from the App Store.
        var installsAutomatically: Bool {
            get { false }
            set {}
        }
    #endif

    @ObservationIgnored private let stack: MatterStack

    init(stack: MatterStack) {
        self.stack = stack
        #if canImport(Sparkle)
            isAvailable = UpdatePolicy.updatesItself(info: Bundle.main.infoDictionary ?? [:]) && !stack.isDemo
        #else
            isAvailable = false
        #endif
        super.init()
        #if canImport(Sparkle)
            if isAvailable { start() }
        #endif
    }

    /// Checks for updates and shows the result, or brings a pending update forward.
    func checkForUpdates() {
        #if canImport(Sparkle)
            // Lumen may be running from the menu bar only, so it comes forward to show it.
            NSApp.activate()
            controller?.checkForUpdates(nil)
        #endif
    }
}

#if canImport(Sparkle)
    extension SoftwareUpdater {
        /// Starts Sparkle and follows the state that the update controls show.
        private func start() {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
            self.controller = controller
            let updater = controller.updater
            canCheckForUpdates = updater.canCheckForUpdates
            lastCheckDate = updater.lastUpdateCheckDate
            // Sparkle changes these on the main thread, and also when its permission prompt
            // or its update alert's checkbox changes them.
            observations = [
                updater.observe(\.canCheckForUpdates) { [weak self] updater, _ in
                    MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
                },
                updater.observe(\.lastUpdateCheckDate) { [weak self] updater, _ in
                    MainActor.assumeIsolated { self?.lastCheckDate = updater.lastUpdateCheckDate }
                },
                updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        self?.withMutation(keyPath: \.checksAutomatically) {}
                    }
                },
                updater.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in
                    MainActor.assumeIsolated {
                        self?.withMutation(keyPath: \.installsAutomatically) {}
                    }
                },
            ]
        }
    }

    // Sparkle calls its delegates on the main thread, so the conformances are isolated to it.
    extension SoftwareUpdater: SPUUpdaterDelegate {
        /// Holds the relaunch after an update while a firmware update is under way, unless the
        /// person chooses to stop it: Lumen sends the firmware, so quitting stops the update.
        func updater(
            _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
            untilInvokingBlock installHandler: @escaping () -> Void
        ) -> Bool {
            let relaunch = UpdatePolicy.relaunch(firmwareUpdates: stack.devicesUpdatingFirmware) {
                FirmwareQuitGuard.allows(.relaunch, stack: stack)
            }
            switch relaunch {
            case .now(let confirmed):
                // Sparkle quits Lumen next, which mustn't ask a second time.
                if confirmed { FirmwareQuitGuard.hasConfirmed = true }
                return false
            case .afterFirmwareUpdates:
                postponedRelaunch = installHandler
                Task { await relaunchAfterFirmwareUpdates() }
                return true
            }
        }

        /// Relaunches into the update once no firmware update is under way.
        private func relaunchAfterFirmwareUpdates() async {
            let updating = Observations { [stack] in !stack.devicesUpdatingFirmware.isEmpty }
            for await isUpdating in updating where !isUpdating {
                break
            }
            let relaunch = postponedRelaunch
            postponedRelaunch = nil
            relaunch?()
        }

        /// Lets quitting ask about firmware updates again if Sparkle stopped before it quit Lumen.
        func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
            FirmwareQuitGuard.hasConfirmed = false
        }
    }

    extension SoftwareUpdater: SPUStandardUserDriverDelegate {
        var supportsGentleScheduledUpdateReminders: Bool { true }

        /// Lets Sparkle show an update it found on its own only while the person is using
        /// Lumen; otherwise the update waits as a reminder. Sparkle would also bring a
        /// background app forward right after launch, such as at login, which Lumen avoids.
        func standardUserDriverShouldHandleShowingScheduledUpdate(
            _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
        ) -> Bool {
            UpdatePolicy.showsScheduledUpdate(inImmediateFocus: immediateFocus, appIsActive: NSApp.isActive)
        }

        func standardUserDriverWillHandleShowingUpdate(
            _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
        ) {
            pendingVersion = UpdatePolicy.reminderVersion(
                for: update.displayVersionString, shownBySparkle: handleShowingUpdate)
        }

        func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
            pendingVersion = nil
        }

        func standardUserDriverWillFinishUpdateSession() {
            pendingVersion = nil
        }
    }
#endif
