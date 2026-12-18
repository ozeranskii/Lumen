import XCTest

/// Adds each emulated Matter device that `just test-emulators` starts and checks that Lumen
/// offers exactly the controls its clusters allow.
///
/// The devices come from the Matter SDK's all-devices-app, one of each device type Lumen
/// supports and a light behind a bridge. The recipe passes their setup codes and the test
/// attestation certificates in environment variables; without them, as in `just test-ui`
/// and CI, the tests skip. Each test removes the device it added, so Lumen's list stays
/// as it was.
@MainActor
final class EmulatedDeviceTests: XCTestCase {
    private var app: XCUIApplication!
    private let environment = ProcessInfo.processInfo.environment

    /// The light controls Lumen can show, by accessibility label.
    private enum Control: String, CaseIterable {
        case brightness = "Brightness"
        case colorTemperature = "Color Temperature"
        case color = "Color"
        case saturation = "Saturation"
    }

    override func setUp() async throws {
        guard let roots = environment["LUMEN_DEVELOPMENT_PAA_ROOTS"],
            let signers = environment["LUMEN_DEVELOPMENT_CD_SIGNERS"]
        else { throw XCTSkip("Run these tests with `just test-emulators`.") }
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = [
            "-LumenDevelopmentPAARoots", roots,
            "-LumenDevelopmentCDSigners", signers,
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-ApplePersistenceIgnoreState", "YES",
        ]
        app.launch()
        XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 10))
    }

    override func tearDown() async throws {
        app?.terminate()
    }

    func testOnOffPlugInUnit() throws { try add("on-off-plug-in-unit", expecting: []) }

    func testDimmablePlugInUnit() throws { try add("dimmable-plug-in-unit", expecting: [.brightness]) }

    func testMountedOnOffControl() throws { try add("mounted-on-off-control", expecting: []) }

    func testMountedDimmableLoadControl() throws {
        try add("mounted-dimmable-load-control", expecting: [.brightness])
    }

    func testOnOffLight() throws { try add("on-off-light", expecting: []) }

    func testDimmableLight() throws { try add("dimmable-light", expecting: [.brightness]) }

    func testColorTemperatureLight() throws {
        try add("color-temperature-light", expecting: [.brightness, .colorTemperature])
    }

    func testExtendedColorLight() throws {
        try add("extended-color-light", expecting: [.brightness, .colorTemperature, .color, .saturation])
    }

    func testBridgedDimmableLight() throws { try add("bridged-dimmable-light", expecting: [.brightness]) }

    // MARK: Helpers

    /// Adds the device with its setup code, checks the controls on the page Lumen then
    /// selects, and removes the device again.
    private func add(_ device: String, expecting controls: Set<Control>) throws {
        let variable = "LUMEN_EMULATOR_" + device.uppercased().replacingOccurrences(of: "-", with: "_")
        let code = try XCTUnwrap(environment[variable], "No setup code for \(device)")
        let sidebarRows = app.outlines["Sidebar"].outlineRows
        let rowsBefore = sidebarRows.count

        menuItem("File", "Add Light from Another App…").click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let field = sheet.textFields["Setup Code"]
        field.click()
        field.typeText(code)
        sheet.buttons["Add"].click()

        // Commissioning takes a few seconds; the sheet closes and Lumen selects the device.
        let power = app.checkBoxes.matching(NSPredicate(format: "label BEGINSWITH %@", "Power")).firstMatch
        XCTAssertTrue(power.waitForExistence(timeout: 60), "\(device) wasn't added")
        // Lumen reads the device's clusters after adding it, so its controls follow.
        for control in Control.allCases where controls.contains(control) {
            XCTAssertTrue(
                app.sliders[control.rawValue].waitForExistence(timeout: 15), "\(device): no \(control.rawValue)"
            )
        }
        if controls.isEmpty {
            // Nothing to wait for: give the clusters time to arrive before checking that
            // no control does.
            Thread.sleep(forTimeInterval: 5)
        }
        for control in Control.allCases where !controls.contains(control) {
            XCTAssertFalse(app.sliders[control.rawValue].exists, "\(device): unexpected \(control.rawValue)")
        }

        power.click()
        let turnedOn = expectation(for: NSPredicate(format: "value == 1"), evaluatedWith: power)
        wait(for: [turnedOn], timeout: 10)

        remove(device, leaving: rowsBefore, in: sidebarRows)
    }

    /// Removes the selected device and waits until the sidebar is back to the rows it had.
    ///
    /// Lumen first asks the device to leave its fabric, then forgets it. If the device
    /// doesn't answer, the test fails and removes it from Lumen only, so it isn't left behind.
    private func remove(_ device: String, leaving rows: Int, in sidebarRows: XCUIElementQuery) {
        menuItem("Light", "Remove from Lumen…").click()
        let dialog = app.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "\(device): no confirmation")
        dialog.buttons["Remove"].click()
        let fallback = app.sheets.buttons["Remove from Lumen Only"]
        let deadline = Date.now.addingTimeInterval(30)
        while sidebarRows.count != rows, Date.now < deadline {
            if fallback.exists {
                XCTFail("\(device) didn't leave Lumen's fabric")
                fallback.click()
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(sidebarRows.count, rows, "\(device) wasn't removed")
    }

    private func menuItem(_ menu: String, _ item: String) -> XCUIElement {
        let menuBarItem = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(menuBarItem.waitForExistence(timeout: 5), "No \(menu) menu")
        menuBarItem.click()
        return menuBarItem.menuItems[item]
    }
}
