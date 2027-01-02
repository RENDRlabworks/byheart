import XCTest

/// Saves from Safari's real share sheet into the real store in the App Group, then looks in the app.
@MainActor
final class ShareTests: XCTestCase {
    private let app = XCUIApplication()
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    override func setUp() async throws {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["Add quote"].firstMatch.waitForExistence(timeout: 20), "The synced store did not open")
        safari.launch()
        safari.open(URL(string: "https://example.com")!)
    }

    /// The toolbar's Share button sends the page, so the source fills itself in.
    func testSharePageWithSelection() {
        select(paragraph: "This domain is for use")
        record("page-1-selected")
        sharePage("page")
        saveFromShareSheet("page", source: "Example Domain", note: "For the toast at the wedding. Say it slowly, look at both of them, and wait until every glass is full before the last word.")
    }

    /// Share in the menu over selected text sends only the words.
    func testShareSelectedText() {
        select(paragraph: "Este dominio")
        record("text-1-callout")
        let share = item("Share")
        for _ in 0..<3 where !share.exists {
            item("Show more items", "Forward", "chevron.forward").tap()
            sleep(1)
        }
        record("text-2-callout")
        share.tap()
        saveFromShareSheet("text", source: nil)
    }

    /// iOS can close the form in the middle of a quote, and so can whoever closes Safari.
    func testAnUnfinishedQuoteWaitsInTheApp() {
        select(paragraph: "L\u{2019}usage de ce domaine")
        sharePage("unfinished")
        let words = openForm("unfinished")
        write("Half a thou")
        safari.navigationBars["Add quote"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: safari.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        sleep(2)
        record("unfinished-6-swiped")
        XCTAssertTrue(box("note").exists, "A swipe closed the form")
        safari.terminate()

        app.activate()
        finishInTheApp("unfinished", words: words)
    }

    /// The form in Safari can stay open while its quote is finished in the app.
    func testSavingInBothPlacesMakesOneQuote() {
        select(paragraph: "\u{0414}\u{0430}\u{043D}\u{043D}\u{044B}\u{0439} \u{0434}\u{043E}\u{043C}\u{0435}\u{043D}")
        sharePage("both")
        let words = openForm("both")
        write("Half a thou")
        app.activate()
        finishInTheApp("both", words: words)

        safari.activate()
        let save = safari.buttons["save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "Safari closed the form")
        save.tap()
        XCTAssertTrue(safari.staticTexts["You already saved this quote"].waitForExistence(timeout: 10))
        record("both-8-again")
        safari.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(safari.staticTexts["Discard this quote?"].waitForExistence(timeout: 5))
        sleep(1)
        record("both-9-discard")
        safari.buttons["confirm"].firstMatch.tap()
        XCTAssertTrue(box("note").waitForNonExistence(timeout: 20), "The form did not close")
        app.activate()
        XCTAssertTrue(rows(with: words).firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows(with: words).count, 1)
        XCTAssertFalse(notice.exists)
    }

    func testProbe0Untouched() { probe("0", note: nil) }
    func testProbe0Changed() { probe("0", note: "Half a thou") }
    func testProbe1Untouched() { probe("1", note: nil) }
    func testProbe2Changed() { probe("2", note: "Half a thou") }

    private func probe(_ variant: String, note: String?) {
        app.terminate()
        app.launchArguments = ["-probe-modal", variant]
        app.launch()
        XCTAssertTrue(app.buttons["Add quote"].firstMatch.waitForExistence(timeout: 20))
        safari.activate()
        select(paragraph: "Este dominio")
        let name = "probe\(variant)-\(note == nil ? "untouched" : "changed")"
        sharePage(name)
        _ = openForm(name)
        sleep(6)
        if let note { write(note) }
        for height in [0.5, 0.05] {
            guard box("quote").exists else { break }
            print("PROBE-RESULT \(name) bar \(safari.navigationBars["Add quote"].firstMatch.frame)")
            safari.navigationBars["Add quote"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height))
                .press(forDuration: 0.05, thenDragTo: safari.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            sleep(3)
            record("\(name)-6-swiped-\(height)")
            print("PROBE-RESULT \(name) from \(height): form is \(box("quote").exists ? "still open" : "closed")")
        }
        XCUIDevice.shared.press(.home)
        sleep(3)
        safari.terminate()
        app.activate()
        print("PROBE-RESULT \(name) notice \(notice.waitForExistence(timeout: 5))")
        record("\(name)-7-app")
        if notice.exists {
            app.buttons["Discard"].tap()
            app.buttons["confirm"].tap()
            sleep(1)
        }
    }

    private var notice: XCUIElement { app.staticTexts["You have an unfinished quote from another app"] }

    private func finishInTheApp(_ name: String, words: String) {
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "The app did not find the quote")
        sleep(1)
        record("\(name)-6-notice")
        app.buttons["Continue"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "note-input").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "Half a thou")
        sleep(1)
        record("\(name)-7-continue")
        app.buttons["save"].tap()
        XCTAssertTrue(rows(with: words).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5))
    }

    private func rows(with words: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier == 'quote-row' AND label CONTAINS %@", words))
    }

    private func sharePage(_ name: String) {
        safari.buttons["MoreMenuButton"].firstMatch.tap()
        let share = item("Share")
        if !share.waitForExistence(timeout: 3) { safari.buttons["MoreMenuButton"].firstMatch.tap() }
        record("\(name)-2-menu")
        share.tap()
    }

    private func select(paragraph: String) {
        let text = safari.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", paragraph)).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 30))
        // Safari covers the page with a tip the first time, and any touch only closes the tip.
        let tip = safari.buttons["xmark.circle.fill"].firstMatch
        if tip.waitForExistence(timeout: 5) { tip.tap() }
        // The words can be there before the page is, and then the rest of it takes the selection away.
        XCTAssertTrue(safari.buttons["ReloadButton"].firstMatch.waitForExistence(timeout: 30), "The page did not finish loading")
        sleep(1)
        text.press(forDuration: 1.2)
        XCTAssertTrue(item("Copy").waitForExistence(timeout: 5), "No text was selected")
    }

    private func item(_ labels: String...) -> XCUIElement {
        let matches = labels.map { NSPredicate(format: "label BEGINSWITH %@ OR identifier == %@", $0, $0) }
        let types = NSPredicate(format: "elementType IN %@", [XCUIElement.ElementType.button, .menuItem, .cell].map(\.rawValue))
        let query = NSCompoundPredicate(andPredicateWithSubpredicates: [types, NSCompoundPredicate(orPredicateWithSubpredicates: matches)])
        return safari.descendants(matching: .any).matching(query).firstMatch
    }

    private func box(_ name: String) -> XCUIElement {
        safari.descendants(matching: .any).matching(identifier: "\(name)-input").firstMatch
    }

    private func write(_ note: String) {
        let box = box("note")
        box.tap()
        sleep(1)
        box.typeText(note)
        wait(for: [expectation(for: NSPredicate(format: "value ENDSWITH %@", String(note.suffix(10))), evaluatedWith: box)], timeout: 10)
        sleep(1)
    }

    /// Returns the words that were sent along.
    private func openForm(_ name: String) -> String {
        sleep(3)
        record("\(name)-3-share-sheet")
        let byheart = item("Byheart")
        if !byheart.waitForExistence(timeout: 5) {
            item("More").tap()
            sleep(2)
            record("\(name)-4-more")
        }
        byheart.tap()

        XCTAssertTrue(box("quote").waitForExistence(timeout: 15), "The form did not open")
        sleep(1)
        record("\(name)-5-form")
        let words = box("quote").value as? String ?? ""
        XCTAssertFalse(words.isEmpty || words == "What did they say?", "The selected text was not filled in")
        return words
    }

    private func saveFromShareSheet(_ name: String, source: String?, note: String? = nil) {
        let words = openForm(name)
        if let source { XCTAssertEqual(box("source").value as? String, source) }
        if let note {
            write(note)
            record("\(name)-5-note")
            XCTAssertLessThan(box("note").frame.maxY + 4, safari.keyboardTop, "The keyboard covers the note")
            XCTAssertTrue(safari.buttons["save"].firstMatch.isHittable, "The keyboard covers Save")
        }
        safari.buttons["save"].firstMatch.tap()
        // iOS once took nine seconds to close the form after it had saved.
        XCTAssertTrue(box("quote").waitForNonExistence(timeout: 20), "One tap did not save")

        app.activate()
        XCTAssertTrue(rows(with: words).firstMatch.waitForExistence(timeout: 10), "The app did not pick up the shared quote")
        XCTAssertFalse(notice.exists, "Nothing is left to finish")
        record("\(name)-6-saved")
        if note != nil {
            let search = app.descendants(matching: .any).matching(identifier: "search-input").firstMatch
            search.tap()
            search.typeText("wedding")
            let reason = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'Note: '", words)
            XCTAssertTrue(app.buttons.matching(identifier: "quote-row").matching(reason).firstMatch.waitForExistence(timeout: 10), "The note was not saved")
            record("\(name)-7-found")
        }
    }

    /// Keeps a picture and the element tree, because share sheets change between iOS versions.
    private func record(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        let tree = XCTAttachment(string: safari.debugDescription)
        tree.name = "\(name)-tree"
        for attachment in [shot, tree] {
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

extension XCUIApplication {
    /// The top of the keyboard, with its row of suggestions. The frame of a box behind it ends right there,
    /// so one that is all in view ends a little higher.
    var keyboardTop: CGFloat {
        let suggestions = otherElements["SystemInputAssistantView"].firstMatch
        return (suggestions.exists ? suggestions : keyboards.firstMatch).frame.minY
    }
}
