import XCTest

/// Runs the system accessibility audit on each of Lumen's main screens.
///
/// The app starts in demo mode, so the audits see the same made-up lights every time and
/// never touch a Matter fabric or real lights. Launch arguments set every preference the
/// tests depend on: they land in the argument domain, which isn't saved, so the tests
/// leave the app's settings as they were.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        // Record every issue an audit finds, not just the first.
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = [
            "-LumenDemo", "YES",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-ApplePersistenceIgnoreState", "YES",
            "-showInDock", "YES",
        ]
    }

    override func tearDown() async throws {
        app.terminate()
    }

    func testAllLights() throws {
        launch()
        try audit()
    }

    func testRoom() throws {
        launch()
        sidebarRow("Entrance").click()
        try audit()
    }

    func testLight() throws {
        launch()
        sidebarRow("Hallway").click()
        try audit()
    }

    func testLightSettings() throws {
        launch(showingLightSettings: true)
        sidebarRow("Hallway").click()
        XCTAssertTrue(app.buttons["Diagnostics…"].waitForExistence(timeout: 5))
        try audit()
    }

    func testDiagnostics() throws {
        launch(showingLightSettings: true)
        sidebarRow("Hallway").click()
        let diagnostics = app.buttons["Diagnostics…"]
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
        diagnostics.click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
        try audit()
    }

    func testAddLight() throws {
        launch()
        menuItem("File", "Add Light from Another App…").click()
        XCTAssertTrue(app.sheets.firstMatch.waitForExistence(timeout: 5))
        try audit()
    }

    func testSettings() throws {
        launch()
        menuItem("Lumen", "Settings…").click()
        XCTAssertTrue(app.windows["com_apple_SwiftUI_Settings_window"].waitForExistence(timeout: 5))
        try audit()
    }

    func testMenuBarPanel() throws {
        app.launchArguments += ["-LumenMenuBarPanel", "YES"]
        launch()
        XCTAssertTrue(app.windows["Menu Bar Panel"].waitForExistence(timeout: 5))
        try audit()
    }

    // MARK: Helpers

    private func launch(showingLightSettings: Bool = false) {
        app.launchArguments += ["-showsLightInspector", showingLightSettings ? "YES" : "NO"]
        app.launch()
        XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 10))
    }

    private func sidebarRow(_ title: String) -> XCUIElement {
        let row = app.outlines.firstMatch.staticTexts[title]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No sidebar row named \(title)")
        return row
    }

    private func menuItem(_ menu: String, _ item: String) -> XCUIElement {
        let menuBarItem = app.menuBars.menuBarItems[menu]
        XCTAssertTrue(menuBarItem.waitForExistence(timeout: 5), "No \(menu) menu")
        menuBarItem.click()
        return menuBarItem.menuItems[item]
    }

    /// Audits the app for every issue type except contrast, recording every issue except
    /// the ones ``isSystemOverlay(_:)``, ``isWindowContent(_:)``, ``isFrameworkContainer(_:)``,
    /// ``isSystemPopUpAction(_:)`` and ``isUnattributed(_:)`` describe.
    ///
    /// The contrast audit doesn't hold up on translucent surfaces: it fails the system's
    /// own text there, such as the Settings window's title and every sidebar row, the
    /// selected one included, so its results can't tell Lumen's issues apart. Lumen's
    /// text colors are tokens with high-contrast variants in the asset catalog instead.
    private func audit() throws {
        try app.performAccessibilityAudit(for: .all.subtracting(.contrast)) { [self] issue in
            isSystemOverlay(issue) || isWindowContent(issue) || isFrameworkContainer(issue)
                || isSystemPopUpAction(issue) || isUnattributed(issue)
        }
    }

    /// Whether the issue is on an element the system draws over the app rather than one
    /// Lumen creates: the Touch Bar, which virtual machines such as CI runners show, or a
    /// help tag, which appears when the pointer happens to rest on a control.
    private func isSystemOverlay(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard let type = issue.element?.elementType else { return false }
        return type == .touchBar || type == .helpTag
    }

    /// Whether the issue is a missing description on the group that holds a window's
    /// content: SwiftUI's hosting view, which assistive technologies skip over.
    private func isWindowContent(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard issue.auditType == .sufficientElementDescription,
            let element = issue.element, element.elementType == .group, element.label.isEmpty
        else { return false }
        return app.windows.allElementsBoundByIndex.contains { $0.frame == element.frame }
    }

    /// Whether the issue is a missing description on a group that only holds other
    /// elements, such as a sidebar section: SwiftUI creates those groups itself, and
    /// assistive technologies describe their contents instead.
    private func isFrameworkContainer(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard issue.auditType == .sufficientElementDescription,
            let element = issue.element, element.elementType == .group, element.label.isEmpty
        else { return false }
        return element.children(matching: .any).count > 0
    }

    /// Whether the issue is a missing action on a system pop-up button, such as a form's
    /// `Picker`: the system draws it and handles its actions.
    private func isSystemPopUpAction(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        issue.auditType == .action && issue.element?.elementType == .popUpButton
    }

    /// Whether the issue is a parent-child mismatch the audit can't attribute to an
    /// element: with nothing to point at, it can't be checked or fixed in the app.
    private func isUnattributed(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        issue.auditType == .parentChild && issue.element == nil
    }
}
