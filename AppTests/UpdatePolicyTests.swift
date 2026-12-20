import Testing

@Suite("Software update policy")
struct UpdatePolicyTests {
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

    @Test(
        "Sparkle shows a scheduled update only in focus while Lumen is active",
        arguments: [(true, true, true), (true, false, false), (false, true, false), (false, false, false)]
    )
    func showsScheduledUpdate(immediateFocus: Bool, appIsActive: Bool, shows: Bool) {
        #expect(UpdatePolicy.showsScheduledUpdate(inImmediateFocus: immediateFocus, appIsActive: appIsActive) == shows)
    }

    @Test("The reminder names an update that Sparkle doesn't show itself")
    func reminderVersion() {
        #expect(UpdatePolicy.reminderVersion(for: "2.4.0", shownBySparkle: false) == "2.4.0")
        #expect(UpdatePolicy.reminderVersion(for: "2.4.0", shownBySparkle: true) == nil)
    }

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

    @Test("During a firmware update, Lumen asks and relaunches as the person chooses")
    func relaunchDuringFirmwareUpdate() {
        #expect(UpdatePolicy.relaunch(firmwareUpdates: ["Desk Lamp"]) { true } == .now(confirmed: true))
        #expect(UpdatePolicy.relaunch(firmwareUpdates: ["Desk Lamp"]) { false } == .afterFirmwareUpdates)
    }
}
