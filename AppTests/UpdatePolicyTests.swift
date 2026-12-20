import Testing

/// Tests of UpdatePolicy, the decisions behind Lumen's software updates.
@Suite("Software update policy")
struct UpdatePolicyTests {
    /// A build updates itself only when its Info.plist names a feed and a public key.
    @Test("A build updates itself only with both a feed and a public key")
    func updatesItself() {
        let feed = "https://example.com/appcast.xml"
        let key = "ty8TDG7heGLPxLgmx5A/qkKIzYn7fkOUBoDdtdH/Oac="
        #expect(UpdatePolicy.updatesItself(info: ["SUFeedURL": feed, "SUPublicEDKey": key]))
        #expect(!UpdatePolicy.updatesItself(info: ["SUFeedURL": feed, "SUPublicEDKey": ""]))
        #expect(!UpdatePolicy.updatesItself(info: ["SUFeedURL": "", "SUPublicEDKey": key]))
        #expect(!UpdatePolicy.updatesItself(info: ["SUFeedURL": feed]))
        #expect(!UpdatePolicy.updatesItself(info: [:]))
        #expect(!UpdatePolicy.updatesItself(info: ["SUFeedURL": feed, "SUPublicEDKey": 1]))
    }

    /// Sparkle shows a scheduled update only when it would in focus and Lumen is active.
    @Test(
        "Sparkle shows a scheduled update only in focus while Lumen is active",
        arguments: [(true, true, true), (true, false, false), (false, true, false), (false, false, false)]
    )
    func showsScheduledUpdate(immediateFocus: Bool, appIsActive: Bool, shows: Bool) {
        #expect(UpdatePolicy.showsScheduledUpdate(inImmediateFocus: immediateFocus, appIsActive: appIsActive) == shows)
    }

    /// The reminder names the version of an update that Sparkle leaves to it.
    @Test("The reminder names an update that Sparkle doesn't show itself")
    func reminderVersion() {
        #expect(UpdatePolicy.reminderVersion(for: "2.4.0", shownBySparkle: false) == "2.4.0")
        #expect(UpdatePolicy.reminderVersion(for: "2.4.0", shownBySparkle: true) == nil)
    }

    /// Without firmware updates under way, Lumen relaunches into the update without asking.
    @Test("Without firmware updates, Lumen relaunches without asking")
    func relaunchWithoutFirmwareUpdates() {
        var asked = false
        let relaunch = UpdatePolicy.relaunch(firmwareUpdates: []) {
            asked = true
            return false
        }
        #expect(relaunch == .now(confirmed: false))
        #expect(!asked)
    }

    /// During a firmware update, Lumen relaunches now or later as the person chooses.
    @Test("During a firmware update, Lumen asks and relaunches as the person chooses")
    func relaunchDuringFirmwareUpdate() {
        #expect(UpdatePolicy.relaunch(firmwareUpdates: ["Desk Lamp"]) { true } == .now(confirmed: true))
        #expect(UpdatePolicy.relaunch(firmwareUpdates: ["Desk Lamp"]) { false } == .afterFirmwareUpdates)
    }
}
