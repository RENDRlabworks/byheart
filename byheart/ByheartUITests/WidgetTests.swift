import XCTest

/// Adds the widget from iOS's own list and taps it on the Home Screen.
@MainActor
final class WidgetTests: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var theme = "system"

    override func setUp() async throws {
        continueAfterFailure = false
    }

    /// The other tests expect the theme that follows the system.
    override func tearDown() async throws {
        guard theme != "system" else { return }
        app.launch()
        pick("system")
    }

    func testAddingAndTappingTheWidget() {
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["8 quotes"].waitForExistence(timeout: 20))
        // The app stays open behind the Home Screen, with the quotes of the demo.
        pick("firefly")
        openList()
        for size in ["small", "medium", "large"] {
            sleep(3)
            record("widget-list-\(size)-firefly")
            if size != "large" { home.swipeLeft() }
        }
        home.swipeRight()
        sleep(1)
        addWidget()

        let widget = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Quote of the day' AND label CONTAINS 'William Morris'")).firstMatch
        XCTAssertTrue(widget.waitForExistence(timeout: 20), "The widget does not show the quote of the day")
        waitForColors(of: widget, areDark: true)
        record("widget-medium-firefly")
        widget.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "A tap did not open the app")
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 10), "A tap did not open the quote")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Have nothing in your houses'")).firstMatch.exists)

        app.buttons["Back"].firstMatch.tap()
        pick("system")
        XCUIDevice.shared.press(.home)
        // The one that is there already follows the new theme.
        waitForColors(of: widget, areDark: false)
        record("widget-medium")
        openList()
        home.swipeLeft()
        sleep(1)
        home.swipeLeft()
        sleep(1)
        addWidget()
        record("widget-large")
    }

    /// From the library to the list of themes and back.
    private func pick(_ name: String) {
        let settings = app.buttons["Settings"].firstMatch, choice = app.buttons["theme-\(name)"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        XCTAssertTrue(app.buttons["settings-Theme"].waitForExistence(timeout: 5))
        app.buttons["settings-Theme"].tap()
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        theme = name
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settings-Theme"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    /// The background and the words both have to be in the theme's colours: light words on dark, or the other way around.
    /// iOS can take a few seconds to draw a widget again. Until then it shows the old one, or nothing that a test can find.
    private func waitForColors(of widget: XCUIElement, areDark: Bool) {
        var background = 0, words = 0
        for _ in 0..<15 {
            let shades = shades(of: widget)
            guard shades.count > 100 else {
                sleep(2)
                continue
            }
            // Most of a widget is background, and a good tenth of it is letters.
            background = shades[shades.count / 2]
            words = areDark ? shades[shades.count * 97 / 100] : shades[shades.count * 3 / 100]
            if areDark ? background < 80 && words > 150 : background > 200 && words < 120 { return }
            sleep(2)
        }
        record("widget-wrong-colors")
        XCTFail("The background is \(background) and the words are \(words), from 0 for black to 255 for white")
    }

    /// How light each point of it is, from the darkest to the lightest.
    private func shades(of element: XCUIElement) -> [Int] {
        guard element.exists else { return [] }
        let shot = XCUIScreen.main.screenshot().image, frame = element.frame
        let crop = CGRect(x: frame.minX * shot.scale, y: frame.minY * shot.scale, width: frame.width * shot.scale, height: frame.height * shot.scale)
        let width = Int(frame.width), height = Int(frame.height)
        guard width > 0, height > 0, let picture = shot.cgImage?.cropping(to: crop), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let data = context.data else { return [] }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return UnsafeRawBufferPointer(start: data, count: width * height).map(Int.init).sorted()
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
