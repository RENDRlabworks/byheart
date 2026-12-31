import XCTest

/// Adds the widget from iOS's own list and taps it on the Home Screen.
@MainActor
final class WidgetTests: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testAddingAndTappingTheWidget() {
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["8 quotes"].waitForExistence(timeout: 20))
        // The app stays open behind the Home Screen, with the quotes of the demo.
        openList()
        for size in ["small", "medium", "large"] {
            sleep(3)
            record("widget-list-\(size)")
            if size != "large" { home.swipeLeft() }
        }
        home.swipeRight()
        sleep(1)
        addWidget()
        record("widget-medium")

        let widget = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Quote of the day' AND label CONTAINS 'William Morris'")).firstMatch
        XCTAssertTrue(widget.waitForExistence(timeout: 20), "The widget does not show the quote of the day")
        widget.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "A tap did not open the app")
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 10), "A tap did not open the quote")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Have nothing in your houses'")).firstMatch.exists)

        openList()
        home.swipeLeft()
        sleep(1)
        home.swipeLeft()
        sleep(1)
        addWidget()
        record("widget-large")
    }

    /// Goes from the app to Byheart's page in the list of widgets.
    private func openList() {
        XCUIDevice.shared.press(.home)
        sleep(2)
        // An empty spot low on the screen, above the Dock. An icon there would open its menu instead.
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74)).press(forDuration: 2)
        let edit = item("Edit")
        if !edit.waitForExistence(timeout: 5), item("Edit Home Screen").exists { item("Edit Home Screen").tap() }
        tap(edit, "Edit")
        tap(item("Add Widget"), "Add Widget in the menu")
        let search = home.searchFields.firstMatch
        tap(search, "The search field in the list of widgets")
        search.typeText("Byheart")
        let result = home.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH 'Byheart' AND elementType IN %@", [XCUIElement.ElementType.cell, .button, .staticText].map(\.rawValue)
        )).firstMatch
        tap(result, "Byheart in the list of widgets")
    }

    private func addWidget() {
        let button = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        tap(button, "The Add Widget button")
        XCTAssertTrue(button.waitForNonExistence(timeout: 10), "The list of widgets is still open")
        tap(item("Done"), "Done")
        // iOS shows an empty shape until the widget has been drawn.
        sleep(5)
    }

    private func item(_ label: String) -> XCUIElement {
        home.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// These screens belong to iOS and change between versions, so a missing button leaves a picture and the element tree.
    private func tap(_ element: XCUIElement, _ name: String) {
        if !element.waitForExistence(timeout: 20) {
            record("widget-missing")
            let tree = XCTAttachment(string: home.debugDescription)
            tree.name = "widget-missing-tree"
            tree.lifetime = .keepAlways
            add(tree)
            XCTFail("\(name) is missing")
        }
        element.tap()
        sleep(1)
    }

    private func record(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
