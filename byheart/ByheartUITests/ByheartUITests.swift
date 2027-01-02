import XCTest

@MainActor
final class ByheartUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: String...) {
        app.launchArguments = arguments
        app.launch()
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func field(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: name).element(boundBy: 0)
    }

    private func write(_ text: String, in name: String) {
        field(name).tap()
        type(text, into: field(name))
    }

    /// Letters can still be arriving when `typeText` returns, so this gives the last word time to land.
    private func type(_ text: String, into element: XCUIElement) {
        element.typeText(text)
        let last = text.components(separatedBy: CharacterSet(charactersIn: " ,")).last ?? text
        let hasLanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value ENDSWITH[c] %@", last), object: element)
        _ = XCTWaiter.wait(for: [hasLanded], timeout: 5)
    }

    private var rows: XCUIElementQuery { app.buttons.matching(identifier: "quote-row") }

    private func waitForCount(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5), "Expected \(text)")
    }

    func testAddThenWarnAboutADuplicate() {
        launch("-demo-empty")
        XCTAssertTrue(app.staticTexts["Save your first quote"].waitForExistence(timeout: 10))
        snap("empty")
        app.buttons["Add quote"].firstMatch.tap()
        write("Simplify, simplify.", in: "quote-input")
        write("Thoreau", in: "author-input")
        write("simplicity,wal", in: "tag-input")
        app.buttons["save"].tap()
        waitForCount("1 quote")
        XCTAssertTrue(rows.firstMatch.label.contains("simplicity"))
        XCTAssertTrue(rows.firstMatch.label.contains("wal"))

        app.buttons["Add quote"].firstMatch.tap()
        write("simplify simplify", in: "quote-input")
        write("si", in: "tag-input")
        let suggestion = app.buttons["suggest-simplicity"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        sleep(1)
        snap("form-suggestions")
        XCTAssertLessThan(suggestion.frame.maxY + 4, app.keyboardTop, "The keyboard covers the suggestions")
        suggestion.tap()
        XCTAssertTrue(app.buttons["Remove tag simplicity"].waitForExistence(timeout: 5))
        write("calm,", in: "tag-input")
        XCTAssertTrue(app.buttons["Remove tag calm"].waitForExistence(timeout: 5), "The comma did not finish the tag")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["You already saved this quote"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        snap("duplicate")
        app.buttons["view-saved"].tap()
        XCTAssertTrue(app.staticTexts["Simplify, simplify."].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Save anyway"].tap()
        waitForCount("2 quotes")
    }

    // MARK: Unfinished quotes

    private func openForm(with button: XCUIElement) {
        button.tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 5), "The form did not open")
    }

    private func waitForFormToClose(_ problem: String = "The form did not close") {
        XCTAssertTrue(app.buttons["save"].waitForNonExistence(timeout: 10), problem)
    }

    private func check(_ name: String, says text: String, line: UInt = #line) {
        XCTAssertEqual(field(name).value as? String, text, line: line)
    }

    private func confirm(_ question: String, snapshot: String? = nil) {
        XCTAssertTrue(app.staticTexts[question].waitForExistence(timeout: 5))
        if let snapshot {
            sleep(1)
            snap(snapshot)
        }
        app.buttons["confirm"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForNonExistence(timeout: 5))
    }

    func testAnUnfinishedQuoteIsStillThere() {
        launch("-demo-empty")
        let add = app.buttons["Add quote"].firstMatch, cancel = app.buttons["Cancel"], save = app.buttons["save"]
        let notice = app.staticTexts["You had not saved this quote yet, so it is still here."]
        openForm(with: add)
        cancel.tap()
        waitForFormToClose("An untouched form asked something")
        openForm(with: add)
        write("The cure for anything is salt wat", in: "quote-input")
        write("Dinesen", in: "author-input")
        write("sea,cal", in: "tag-input")
        // It is kept half a second after the last letter.
        sleep(1)
        app.terminate()

        launch("-demo-empty", "-demo-resumed")
        openForm(with: add)
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        sleep(1)
        snap("unfinished-new")
        check("quote-input", says: "The cure for anything is salt wat")
        check("author-input", says: "Dinesen")
        check("tag-input", says: "cal")
        XCTAssertTrue(app.buttons["Remove tag sea"].exists)
        // Nothing new to lose, so nothing to ask, and it stays for the next time.
        cancel.tap()
        waitForFormToClose("It asked about what it keeps anyway")
        openForm(with: add)
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        write("For the beach", in: "note-input")
        cancel.tap()
        XCTAssertTrue(app.staticTexts["Discard this quote?"].waitForExistence(timeout: 5))
        sleep(1)
        snap("unfinished-discard")
        app.buttons["Keep editing"].tap()
        XCTAssertTrue(app.buttons["Keep editing"].waitForNonExistence(timeout: 5))
        check("note-input", says: "For the beach")
        save.tap()
        waitForCount("1 quote")
        for words in ["salt wat", "Dinesen", "sea", "cal"] { XCTAssertTrue(rows.firstMatch.label.contains(words), words) }

        waitForFormToClose()
        openForm(with: add)
        XCTAssertFalse(save.isEnabled, "The saved quote was still in the form")
        write("Not worth keep", in: "quote-input")
        sleep(1)
        cancel.tap()
        confirm("Discard this quote?")
        waitForFormToClose()
        openForm(with: add)
        XCTAssertFalse(save.isEnabled, "The discarded quote was still in the form")
        XCTAssertFalse(notice.exists)
    }

    func testAnUnfinishedEditIsStillThere() {
        launch("-demo")
        waitForCount("8 quotes")
        rows.firstMatch.tap()
        let edit = app.buttons["Edit"]
        openForm(with: edit)
        app.buttons["Remove tag stoicism"].tap()
        write("patie", in: "tag-input")
        sleep(1)
        app.terminate()

        launch("-demo", "-demo-resumed")
        waitForCount("8 quotes")
        // The other way into the same form.
        hold("It is not that we have")
        openForm(with: edit)
        XCTAssertTrue(app.staticTexts["You had not saved these changes yet, so they are still here."].waitForExistence(timeout: 5))
        sleep(1)
        snap("unfinished-edit")
        check("tag-input", says: "patie")
        XCTAssertFalse(app.buttons["Remove tag stoicism"].exists)
        app.buttons["save"].tap()
        waitForFormToClose()
        let tags = NSPredicate(format: "label CONTAINS 'patie' AND NOT (label CONTAINS 'stoicism')")
        wait(for: [expectation(for: tags, evaluatedWith: rows.firstMatch)], timeout: 5)
        // Nothing is left to finish, and another quote never had anything.
        for text in ["It is not that we have", "The mind converts"] {
            hold(text)
            openForm(with: edit)
            XCTAssertFalse(app.buttons["Discard changes"].exists)
            app.buttons["Cancel"].tap()
            waitForFormToClose("An untouched form asked something")
        }
    }

    func testFinishingAndDiscardingWhatWasLeft() {
        launch("-demo", "-demo-unfinished")
        let notice = app.staticTexts["You have an unfinished quote from another app"], cancel = app.buttons["Cancel"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        snap("unfinished-notice")
        openForm(with: app.buttons["Continue"])
        check("author-input", says: "Oscar Wilde")
        check("note-input", says: "Read this to Claire before")
        sleep(1)
        snap("unfinished-continue")
        cancel.tap()
        waitForFormToClose("It asked about what it keeps anyway")
        openForm(with: app.buttons["Continue"])
        app.buttons["save"].tap()
        waitForCount("9 quotes")
        waitForFormToClose()
        XCTAssertTrue(row("looking at the stars").exists)
        // The one before it had to wait.
        XCTAssertTrue(app.staticTexts["I can resist everything except temptation."].waitForExistence(timeout: 5))
        app.buttons["Discard"].tap()
        confirm("Discard this quote?")
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5))
        waitForCount("9 quotes")

        openForm(with: app.buttons["Add quote"].firstMatch)
        let fresh = app.buttons["Start fresh"]
        XCTAssertTrue(fresh.waitForExistence(timeout: 5))
        check("quote-input", says: "There is no charm equal to tenderness of")
        fresh.tap()
        confirm("Discard this quote?")
        XCTAssertTrue(fresh.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["save"].isEnabled)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "A fresh form should be ready for typing")
        cancel.tap()
        waitForFormToClose("A fresh form asked something")

        row("It is not that we have").tap()
        openForm(with: app.buttons["Edit"])
        XCTAssertTrue(app.staticTexts["The saved quote has changed too"].waitForExistence(timeout: 5))
        check("note-input", says: "Read this one every birthday.")
        sleep(1)
        snap("unfinished-clash")
        app.buttons["view-saved"].tap()
        XCTAssertTrue(app.navigationBars["Saved quote"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Read this one every January."].exists)
        app.buttons["Back"].firstMatch.tap()
        let discard = app.buttons["Discard changes"]
        discard.tap()
        confirm("Discard your changes?", snapshot: "unfinished-discard-edit")
        XCTAssertTrue(discard.waitForNonExistence(timeout: 5))
        check("note-input", says: "Read this one every January.")
        cancel.tap()
        waitForFormToClose("An untouched form asked something")
    }

    func testChoosingAndRestoringTheme() {
        launch("-demo")
        waitForCount("8 quotes")
        app.buttons["chip-life"].tap()
        waitForCount("3 of 8 quotes")
        openThemes()
        let cinder = app.buttons["theme-cinder"]
        XCTAssertTrue(cinder.waitForExistence(timeout: 5))
        cinder.tap()
        XCTAssertTrue(cinder.isSelected)
        XCTAssertEqual(cinder.label, "Cinder")
        snap("themes-cinder")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settings-Theme"].waitForExistence(timeout: 5))
        snap("settings-cinder")
        turnOnNotification()
        changeTime("settings-time-cinder")
        app.buttons["Back"].firstMatch.tap()
        waitForCount("3 of 8 quotes")
        snap("library-cinder")
        app.buttons["Clear"].tap()
        waitForCount("8 quotes")
        snap("daily-cinder")
        snapPictures("share-cinder")

        app.terminate()
        launch("-demo")
        waitForCount("8 quotes")
        openThemes()
        XCTAssertTrue(cinder.waitForExistence(timeout: 5))
        XCTAssertTrue(cinder.isSelected)
        let saltwater = app.buttons["theme-saltwater"]
        saltwater.tap()
        XCTAssertTrue(saltwater.isSelected)
        XCTAssertFalse(cinder.isSelected)
        snap("themes-saltwater")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        waitForCount("8 quotes")
        snap("daily-saltwater")
        snapPictures("share-saltwater")
        openThemes()
        let system = app.buttons["theme-system"]
        system.tap()
        XCTAssertTrue(system.isSelected)
    }

    private func openSettings() {
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settings-Theme"].waitForExistence(timeout: 5))
    }

    private func openThemes() {
        openSettings()
        app.buttons["settings-Theme"].tap()
    }

    private func row(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'quote-row' AND label CONTAINS %@", text)).firstMatch
    }

    private func hold(_ text: String) {
        openMenu(of: row(text), showing: "Edit")
    }

    /// When the test Mac freezes for a moment, a long press can count as a tap, which opens the quote.
    /// Only then this goes back and presses once more. A press that does nothing still fails.
    private func openMenu(of element: XCUIElement, showing label: String) {
        let item = app.buttons[label], back = app.buttons["Back"].firstMatch
        element.press(forDuration: 1.2)
        if item.waitForExistence(timeout: 5), !back.exists { return }
        snap("long-press-again")
        XCTAssertTrue(back.exists, "Press and hold did not open the menu")
        back.tap()
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        element.press(forDuration: 1.2)
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Press and hold did not open the menu")
        XCTAssertFalse(back.exists, "Press and hold opened the quote twice")
    }

    /// A tap in the middle of a switch lands on its label, which does nothing.
    private func flip(_ name: String) {
        let toggle = app.switches[name].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func testFavoritesAndSorting() {
        launch("-demo")
        waitForCount("8 quotes")
        hold("I went to the woods")
        sleep(1)
        snap("hold-menu")
        app.buttons["Favorite"].tap()
        app.buttons["chip-favorites"].tap()
        waitForCount("3 of 8 quotes")
        snap("favorites")
        app.buttons["Clear"].tap()
        waitForCount("8 quotes")

        for (order, first) in [("Oldest", "Begin at once to live"), ("Author", "There is no frigate"), ("Newest", "It is not that we have")] {
            app.buttons["sort"].tap()
            XCTAssertTrue(app.buttons[order].waitForExistence(timeout: 5))
            if order == "Author" { snap("sort-menu") }
            app.buttons[order].tap()
            let isFirst = expectation(for: NSPredicate(format: "label CONTAINS %@", first), evaluatedWith: rows.firstMatch)
            wait(for: [isFirst], timeout: 5)
        }
    }

    func testUndoAndRecentlyDeleted() {
        launch("-demo")
        waitForCount("8 quotes")
        hold("The mind converts")
        app.buttons["Delete"].tap()
        waitForCount("7 quotes")
        snap("undo")
        app.buttons["Undo"].tap()
        waitForCount("8 quotes")

        hold("The mind converts")
        app.buttons["Delete"].tap()
        waitForCount("7 quotes")
        openSettings()
        app.buttons["settings-Recently Deleted"].tap()
        waitForCount("2 deleted quotes")
        snap("deleted")
        app.buttons["put-back"].firstMatch.tap()
        waitForCount("1 deleted quote")
        app.buttons["Delete all now"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        snap("deleted-confirm")
        app.buttons["confirm"].tap()
        XCTAssertTrue(app.staticTexts["Nothing here"].waitForExistence(timeout: 5))
        snap("deleted-empty")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        waitForCount("8 quotes")
        XCTAssertTrue(row("The mind converts").exists)
        XCTAssertFalse(app.buttons["Undo"].exists, "It offers to undo something that may be gone for good")
    }

    private func waitForProblem(_ text: String) {
        let problem = app.staticTexts["\(text) Your iPhone is out of storage."].firstMatch
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "Expected \(text)")
    }

    private func tryAgain() {
        app.buttons["Try again"].tap()
        XCTAssertTrue(app.buttons["Try again"].waitForNonExistence(timeout: 5), "It did not work the second time")
    }

    /// Every other save is turned down here, so each change fails once and works when it is tried again.
    func testSayingWhatFailedInTheLibrary() {
        launch("-demo", "-demo-refusing")
        waitForCount("8 quotes")
        let star = app.buttons["daily-favorite"]
        XCTAssertEqual(star.label, "Remove favorite")
        star.tap()
        waitForProblem("This favorite could not be changed.")
        XCTAssertEqual(star.label, "Remove favorite", "The star changed, but that was not saved")
        sleep(1)
        snap("failed-favorite")
        tryAgain()
        wait(for: [expectation(for: NSPredicate(format: "label == 'Favorite'"), evaluatedWith: star)], timeout: 5)

        hold("The mind converts")
        app.buttons["Delete"].tap()
        waitForProblem("This quote could not be deleted.")
        waitForCount("8 quotes")
        tryAgain()
        waitForCount("7 quotes")
        app.buttons["Undo"].tap()
        waitForProblem("This quote could not be put back.")
        waitForCount("7 quotes")
        tryAgain()
        waitForCount("8 quotes")
        XCTAssertTrue(row("The mind converts").exists)
    }

    func testSayingWhatFailedOnOtherScreens() {
        launch("-demo", "-demo-refusing", "-demo-import")
        waitForCount("8 quotes")
        rows.firstMatch.tap()
        let bar = app.navigationBars.buttons
        XCTAssertTrue(bar["Remove favorite"].waitForExistence(timeout: 5))
        bar["Remove favorite"].tap()
        waitForProblem("This favorite could not be changed.")
        XCTAssertTrue(bar["Remove favorite"].exists, "The star changed, but that was not saved")
        sleep(1)
        snap("failed-quote")
        tryAgain()
        XCTAssertTrue(bar["Favorite"].waitForExistence(timeout: 5))

        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        app.buttons["confirm"].tap()
        waitForProblem("This quote could not be deleted.")
        waitForCount("8 quotes")
        tryAgain()
        waitForCount("7 quotes")

        openSettings()
        app.buttons["settings-Recently Deleted"].tap()
        waitForCount("2 deleted quotes")
        app.buttons["put-back"].firstMatch.tap()
        waitForProblem("This quote could not be put back.")
        waitForCount("2 deleted quotes")
        sleep(1)
        snap("failed-deleted")
        tryAgain()
        waitForCount("1 deleted quote")
        app.buttons["Delete all now"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        app.buttons["confirm"].tap()
        waitForProblem("This quote could not be deleted.")
        waitForCount("1 deleted quote")
        tryAgain()
        XCTAssertTrue(app.staticTexts["Nothing here"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()

        app.buttons["settings-Export and import"].tap()
        app.buttons["Import JSON"].tap()
        waitForProblem("Nothing was imported.")
        app.buttons["Import JSON"].tap()
        waitFor(Self.imported)
        app.buttons["Add missing details"].tap()
        waitForProblem("No details were added.")
        sleep(1)
        snap("failed-import")
        app.buttons["Add missing details"].tap()
        waitFor("Added details to 3 quotes. 1 still has other details in the file.")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        waitForCount("9 quotes")
    }

    func testSayingWhatFailedWithTagsAndForms() {
        launch("-demo", "-demo-refusing")
        waitForCount("8 quotes")
        app.buttons["Add quote"].firstMatch.tap()
        write("Simplify, simplify.", in: "quote-input")
        app.buttons["save"].tap()
        waitForProblem("This quote could not be saved.")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        sleep(1)
        snap("failed-form")
        app.buttons["save"].tap()
        waitForCount("9 quotes")

        app.buttons["Tags"].firstMatch.tap()
        waitForCount("8 tags")
        app.buttons["tag-reading"].tap()
        write("s", in: "tag-name")
        app.buttons["save-tag"].tap()
        waitForProblem("This tag could not be saved.")
        app.buttons["save-tag"].tap()
        XCTAssertTrue(app.buttons["tag-readings"].waitForExistence(timeout: 5))

        app.buttons["tag-readings"].tap()
        app.buttons["Delete tag"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        app.buttons["confirm"].tap()
        waitForProblem("This tag could not be deleted.")
        waitForCount("8 tags")
        sleep(1)
        snap("failed-tag")
        tryAgain()
        waitForCount("7 tags")

        app.buttons["tag-work"].tap()
        app.buttons["Merge into another tag"].tap()
        app.buttons["merge-life"].tap()
        app.buttons["merge"].tap()
        waitForProblem("This tag could not be merged.")
        waitForCount("7 tags")
        XCTAssertEqual(app.buttons["tag-life"].label, "life, 3 quotes")
        tryAgain()
        waitForCount("6 tags")
        XCTAssertEqual(app.buttons["tag-life"].label, "life, 5 quotes")
    }

    func testSayingWhatFailedWithANewQuote() {
        launch("-demo", "-demo-new", "-demo-refusing")
        waitForCount("8 quotes")
        let card = app.buttons["daily-quote"], add = app.buttons["daily-add"]
        add.tap()
        waitForProblem("This quote could not be added.")
        waitForCount("8 quotes")
        XCTAssertTrue(add.exists)
        tryAgain()
        XCTAssertTrue(app.staticTexts["Added to your library"].waitForExistence(timeout: 5))
        waitForCount("9 quotes")

        app.terminate()
        launch("-demo", "-demo-new", "-demo-refusing")
        waitForCount("8 quotes")
        card.tap()
        XCTAssertTrue(app.buttons["add-new-quote"].waitForExistence(timeout: 5))
        app.buttons["add-new-quote"].tap()
        waitForProblem("This quote could not be added.")
        XCTAssertTrue(app.buttons["add-new-quote"].exists)
        tryAgain()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        waitForCount("9 quotes")
    }

    func testQuoteOfTheDay() {
        launch("-demo")
        let card = app.buttons["daily-quote"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("Have nothing in your houses"))

        // It starts as one of two favorites.
        let star = app.buttons["daily-favorite"]
        for (label, snapshot) in [("Remove favorite", "daily-star-on"), ("Favorite", "daily-star-off")] {
            let isLabeled = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: star)
            wait(for: [isLabeled], timeout: 5)
            sleep(1)
            snap(snapshot)
            star.tap()
        }
        app.buttons["chip-favorites"].tap()
        waitForCount("2 of 8 quotes")
        app.buttons["Clear"].tap()
        waitForCount("8 quotes")
        openMenu(of: card, showing: "Edit")
        sleep(1)
        snap("daily-menu")
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Edit"].waitForNonExistence(timeout: 5))

        card.tap()
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()

        openSettings()
        turnOnNotification()
        // Off and on again, so the real queue has to remove them and take them back.
        flip("daily-notifies")
        XCTAssertTrue(field("daily-time").waitForNonExistence(timeout: 5))
        flip("daily-notifies")
        XCTAssertTrue(field("daily-time").waitForExistence(timeout: 10))
        sleep(2)
        XCTAssertFalse(app.buttons["Try again"].exists, "iOS turned some of them down")
        snap("settings-daily")
        XCTAssertTrue(app.buttons["daily-time"].label.contains("8:00"), app.buttons["daily-time"].label)
        changeTime("settings-time")
        flip("daily-shown")
        app.buttons["Back"].firstMatch.tap()
        waitForCount("8 quotes")
        XCTAssertFalse(card.exists)
    }

    /// From Settings.
    private func turnOnNotification() {
        flip("daily-notifies")
        // iOS asks only the first time.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) {
            snap("daily-question")
            allow.tap()
        }
        XCTAssertTrue(field("daily-time").waitForExistence(timeout: 10), "The notification did not stay on")
    }

    /// From Settings, with the notification on.
    private func changeTime(_ snapshot: String) {
        let time = app.buttons["daily-time"], hour = app.pickerWheels.firstMatch, before = time.label
        time.tap()
        XCTAssertTrue(hour.waitForExistence(timeout: 5), "A tap does not open the wheels")
        sleep(1)
        snap(snapshot)
        hour.swipeUp()
        // Anywhere else closes them.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(hour.waitForNonExistence(timeout: 5), "The wheels did not close")
        XCTAssertNotEqual(time.label, before)
    }

    func testSayingThatNotificationsAreMissing() {
        launch("-demo", "-demo-refusing")
        openSettings()
        turnOnNotification()
        XCTAssertTrue(app.staticTexts["Some of the coming notifications could not be set."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Try again"].exists)
        sleep(1)
        snap("failed-notifications")
    }

    func testNewQuotes() {
        launch("-demo", "-demo-new")
        let card = app.buttons["daily-quote"], add = app.buttons["daily-add"], star = app.buttons["daily-favorite"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("castles in the air"))
        XCTAssertFalse(star.exists)
        app.buttons["daily-another"].tap()
        let isAnother = expectation(for: NSPredicate(format: "NOT (label CONTAINS 'castles in the air')"), evaluatedWith: card)
        wait(for: [isAnother], timeout: 5)
        sleep(1)
        snap("new-another")
        card.tap()
        XCTAssertTrue(app.buttons["add-new-quote"].waitForExistence(timeout: 5))
        snap("new-quote")
        app.buttons["add-new-quote"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5), "It should now be a quote like any other")
        sleep(1)
        snap("new-quote-added")
        app.buttons["Back"].firstMatch.tap()
        waitForCount("9 quotes")
        XCTAssertTrue(star.exists)
        XCTAssertFalse(add.exists)

        openSettings()
        let topics = app.buttons["settings-Topics"]
        XCTAssertTrue(topics.label.contains("All"))
        topics.tap()
        XCTAssertTrue(app.buttons["topic-nature"].waitForExistence(timeout: 5))
        for name in ["topic-humor", "topic-nature"] { app.buttons[name].tap() }
        XCTAssertTrue(app.buttons["topic-nature"].isSelected)
        XCTAssertFalse(app.buttons["topic-work"].isSelected)
        snap("topics-picked")
        app.buttons["Back"].firstMatch.tap()
        let isCounted = expectation(for: NSPredicate(format: "label CONTAINS '2 of 14'"), evaluatedWith: topics)
        wait(for: [isCounted], timeout: 5)
        snap("settings-new")
        app.buttons["daily-source"].tap()
        XCTAssertTrue(app.buttons["My library"].waitForExistence(timeout: 5))
        sleep(1)
        snap("settings-source")
        app.buttons["My library"].tap()
        XCTAssertTrue(topics.waitForNonExistence(timeout: 5), "Topics only sort new quotes")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        XCTAssertFalse(add.exists)
    }

    func testANewQuoteInAnEmptyLibrary() {
        launch("-demo-empty", "-demo-new")
        let card = app.buttons["daily-quote"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        snap("new-empty")
        openMenu(of: card, showing: "Choose topics")
        sleep(1)
        snap("new-menu")
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Choose topics"].waitForNonExistence(timeout: 5))
        // The simulator's clipboard can take several seconds, and its message would then cover the next one.
        XCTAssertTrue(app.staticTexts["Copied"].waitForExistence(timeout: 15))
        app.buttons["daily-add"].tap()
        XCTAssertTrue(app.staticTexts["Added to your library"].waitForExistence(timeout: 5))
        waitForCount("1 quote")
        XCTAssertTrue(app.buttons["daily-favorite"].exists)
        sleep(1)
        snap("new-added")
    }

    func testBackupReminder() {
        launch("-demo", "-demo-backup-due")
        let reminder = app.staticTexts["Back up your quotes"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
        snap("backup-due")
        app.buttons["Export"].tap()
        XCTAssertTrue(app.staticTexts["No JSON export yet."].waitForExistence(timeout: 5))
        app.buttons["Export JSON"].tap()
        tapInShareSheet("Copy", snapshot: "export-sheet")
        XCTAssertTrue(app.cells["Copy"].waitForNonExistence(timeout: 15))
        sleep(2)
        XCTAssertTrue(app.staticTexts["No JSON export yet."].exists, "A copy is no backup")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        app.buttons["Not now"].tap()
        XCTAssertTrue(reminder.waitForNonExistence(timeout: 5))
        waitForCount("8 quotes")

        // An export from long ago is fine until something changes.
        app.terminate()
        launch("-demo", "-demo-backup-old")
        waitForCount("8 quotes")
        XCTAssertFalse(reminder.exists, "Nothing has changed since the last export")
        rows.firstMatch.tap()
        openForm(with: app.buttons["Edit"])
        write(" Aloud", in: "note-input")
        app.buttons["save"].tap()
        waitForFormToClose()
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(reminder.waitForExistence(timeout: 5), "A changed note is not in the last export")
        sleep(1)
        snap("backup-changed")
        app.buttons["Export"].tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last JSON export' AND label ENDSWITH 'It does not have your latest changes.'"))
        XCTAssertTrue(status.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        snap("backup-status")
    }

    private func openTransfer() {
        openSettings()
        scrollAndTap("settings-Export and import")
        XCTAssertTrue(app.buttons["Import JSON"].waitForExistence(timeout: 5))
    }

    private func waitFor(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 10), "Expected \(text)")
    }

    private static let imported = "Imported 1 quote. 8 were already in your library. 3 have other details in the file."

    func testImportingOtherDetails() {
        launch("-demo", "-demo-import")
        waitForCount("8 quotes")
        openTransfer()
        app.buttons["Import JSON"].tap()
        waitFor(Self.imported)
        for detail in ["Page: Chapter 30", "Note: For the reading group in May.", "Tags: travel", "Note: Read this one every birthday."] {
            waitFor(detail)
        }
        sleep(1)
        snap("import-1-differences")
        app.buttons["Add missing details"].tap()
        waitFor("Added details to 3 quotes. 1 still has other details in the file.")
        XCTAssertFalse(app.buttons["Add missing details"].exists)
        XCTAssertFalse(app.staticTexts["Page: Chapter 30"].exists)
        waitFor("Note: Read this one every birthday.")
        sleep(1)
        snap("import-2-added")
        app.buttons["Import JSON"].tap()
        waitFor("No new quotes. 9 were already in your library. 1 has other details in the file.")

        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        waitForCount("9 quotes")
        row("no frigate").tap()
        waitFor("For the reading group in May.")
        app.buttons["Back"].firstMatch.tap()
        row("short space of time").tap()
        waitFor("Read this one every January.")
    }

    /// Goes through with it, because the system's sheet can exist without being on the screen.
    private func tapInShareSheet(_ label: String, snapshot: String) {
        // Its actions are cells. The page behind it can have a button of the same name.
        let action = app.cells.matching(NSPredicate(format: "label == %@", label)).firstMatch
        let isShown = expectation(for: NSPredicate(format: "exists == 1 AND hittable == 1"), evaluatedWith: action)
        wait(for: [isShown], timeout: 20)
        sleep(1)
        snap(snapshot)
        action.tap()
    }

    private var picture: XCUIElement { field("share-picture") }

    /// From the list to the first quote, its picture in both shapes, and back again.
    private func snapPictures(_ name: String) {
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 5))
        app.buttons["Share"].tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        sleep(1)
        snap(name)
        app.buttons["share-tall"].tap()
        XCTAssertTrue(app.buttons["share-tall"].isSelected)
        snap("\(name)-tall")
        app.buttons["Close"].tap()
        XCTAssertTrue(picture.waitForNonExistence(timeout: 5))
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    }

    func testSharingAPicture() {
        launch("-demo")
        waitForCount("8 quotes")
        rows.firstMatch.tap()
        app.buttons["Share"].tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        XCTAssertTrue(picture.label.contains("a short space of time"))
        XCTAssertFalse(picture.label.contains("January"), "VoiceOver reads out the note")
        XCTAssertTrue(app.buttons["share-square"].isSelected)
        XCTAssertEqual(picture.frame.width, picture.frame.height, accuracy: 1)
        app.buttons["share-tall"].tap()
        XCTAssertTrue(app.buttons["share-tall"].isSelected)
        XCTAssertEqual(picture.frame.height / picture.frame.width, 640 / 360, accuracy: 0.02)
        XCTAssertLessThanOrEqual(picture.frame.maxY, app.buttons["share-tall"].frame.minY)

        // Saving asks for permission the first time, and closes the app if it never says what for.
        app.buttons["Share image"].tap()
        tapInShareSheet("Save Image", snapshot: "share-sheet")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) {
            snap("share-question")
            allow.tap()
        }
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "Saving the picture closed the app")
        XCTAssertTrue(picture.exists)

        app.buttons["Share text"].tap()
        tapInShareSheet("Copy", snapshot: "share-text")
        let isBack = expectation(for: NSPredicate(format: "hittable == 1"), evaluatedWith: app.buttons["Share image"])
        wait(for: [isBack], timeout: 10)
        app.buttons["Close"].tap()
        XCTAssertTrue(picture.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].exists)
    }

    func testSharingFromTheMenus() {
        let card = app.buttons["daily-quote"]
        for (arguments, words) in [(["-demo"], "Have nothing in your houses"), (["-demo", "-demo-new"], "castles in the air")] {
            app.launchArguments = arguments
            app.launch()
            XCTAssertTrue(card.waitForExistence(timeout: 10))
            openMenu(of: card, showing: "Share")
            app.buttons["Share"].tap()
            XCTAssertTrue(picture.waitForExistence(timeout: 10))
            XCTAssertTrue(picture.label.contains(words), picture.label)
            sleep(1)
            snap("share-daily-\(arguments.count)")
            app.buttons["Close"].tap()
            XCTAssertTrue(picture.waitForNonExistence(timeout: 5))
        }
        openMenu(of: rows.firstMatch, showing: "Share")
        app.buttons["Share"].tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        XCTAssertTrue(picture.label.contains("a short space of time"), picture.label)
    }

    func testAQuoteTooLongForASquare() {
        launch("-demo", "-demo-long")
        waitForCount("9 quotes")
        rows.firstMatch.tap()
        app.buttons["Share"].tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        // The shape that shows all of it comes first.
        XCTAssertTrue(app.buttons["share-tall"].isSelected)
        let notice = field("share-too-long")
        XCTAssertFalse(notice.exists)
        sleep(1)
        snap("share-long-tall")
        app.buttons["share-square"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("Tall has room"), notice.label)
        snap("share-long")
    }

    /// Looks again right away. On a slow Mac, a predicate expectation let nine seconds pass between two looks.
    private func waitForWords(_ text: String) {
        let end = Date.now.addingTimeInterval(15)
        var words = ""
        repeat { words = field("heard").exists ? field("heard").label : "" } while !words.contains(text) && Date.now < end
        XCTAssertTrue(words.contains(text), "Heard only: \(words)")
    }

    func testSayingAQuote() {
        launch("-demo-empty")
        app.buttons["Add quote"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        snap("voice-idle")
        app.buttons["Talk"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        waitForWords("The only way to")
        snap("voice-talking")
        XCTAssertFalse(app.buttons["save"].isEnabled)
        waitForWords("be one.")
        app.buttons["Finish"].tap()
        XCTAssertTrue(app.staticTexts["Writing"].waitForExistence(timeout: 5))
        snap("voice-writing")
        XCTAssertTrue(app.staticTexts["Wrote 11 words"].waitForExistence(timeout: 5))
        snap("voice-written")
        XCTAssertEqual(field("quote-input").value as? String, "The only way to have a friend is to be one.")

        // Stopping keeps what was there. Talking again adds to it.
        app.buttons["Talk"].tap()
        waitForWords("The only")
        let place = app.buttons["Finish"].frame
        snap("voice-adding")
        waitForWords("be one.")
        XCTAssertEqual(app.buttons["Finish"].frame, place, "The buttons moved while talking")
        app.buttons["Stop without saving"].tap()
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 5))
        XCTAssertEqual(field("quote-input").value as? String, "The only way to have a friend is to be one.")
        write("Emerson", in: "author-input")
        app.buttons["save"].tap()
        waitForCount("1 quote")
        XCTAssertTrue(rows.firstMatch.label.contains("Emerson"))
    }

    func testVoiceWithoutPermission() {
        launch("-demo-empty", "-demo-voice-off")
        app.buttons["Add quote"].firstMatch.tap()
        app.buttons["Talk"].tap()
        XCTAssertTrue(app.staticTexts["Byheart cannot hear you"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        snap("voice-off")
        write("Typed instead", in: "quote-input")
        XCTAssertEqual(field("quote-input").value as? String, "Typed instead")
    }

    /// Nobody speaks here, so this only shows that iOS asks, and that the real listener says how it went without crashing.
    func testRealListener() {
        launch("-demo-empty", "-demo-voice-real")
        app.buttons["Add quote"].firstMatch.tap()
        app.buttons["Talk"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        for question in ["speech", "microphone"] where allow.waitForExistence(timeout: 10) {
            snap("voice-question-\(question)")
            allow.tap()
            sleep(2)
        }
        let outcome = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH 'Listening ' OR label BEGINSWITH 'Voice ' OR label BEGINSWITH 'Turn on' OR label == 'Nothing heard'"
        )).firstMatch
        XCTAssertTrue(outcome.waitForExistence(timeout: 30), "Nothing says how it went")
        print("Real listener: \(outcome.label)")
        snap("voice-real")
        XCTAssertFalse(app.staticTexts["Byheart cannot hear you"].exists)
        let finish = app.buttons["Finish"]
        if finish.exists {
            sleep(2)
            if finish.exists { finish.tap() }
            XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 10))
            snap("voice-real-after")
        }
        write("Still works", in: "quote-input")
    }

    func testSearchAndTagChips() {
        launch("-demo")
        waitForCount("8 quotes")
        write("optimisme", in: "search-input")
        waitForCount("1 of 8 quotes")
        app.buttons["Clear search"].tap()
        waitForCount("8 quotes")
        XCTAssertFalse(rows.firstMatch.label.contains("Note"), "Without a search, notes stay out of the list")
        write("toast", in: "search-input")
        waitForCount("1 of 8 quotes")
        XCTAssertTrue(rows.firstMatch.label.contains("Note: \u{2026}Good for my toast at Claire"), rows.firstMatch.label)
        app.buttons["Clear search"].tap()
        waitForCount("8 quotes")
        type("january page 1", into: field("search-input"))
        waitForCount("1 of 8 quotes")
        XCTAssertTrue(rows.firstMatch.label.contains("Page 1 \u{00B7} Note: Read this one every January."), rows.firstMatch.label)
        app.buttons["Clear search"].tap()
        waitForCount("8 quotes")
        type("life seneca", into: field("search-input"))
        waitForCount("2 of 8 quotes")
        XCTAssertFalse(rows.firstMatch.label.contains("Note"), "The words in the row already say why")
        app.buttons["chip-life"].tap()
        waitForCount("1 of 8 quotes")
        app.buttons["Clear"].tap()
        waitForCount("8 quotes")
        write("zzz", in: "search-input")
        XCTAssertTrue(app.staticTexts["No quotes match"].waitForExistence(timeout: 5))
        snap("no-matches")
    }

    func testEditAndDeleteAQuote() {
        launch("-demo")
        waitForCount("8 quotes")
        rows.firstMatch.tap()
        app.buttons["Edit"].tap()
        // Right of the words, where a person taps to carry on writing.
        let note = field("note-input")
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.25)).tap()
        let more = " Updated, with enough words for a second line and even a third one below it."
        type(more, into: note)
        sleep(1)
        snap("form-note")
        XCTAssertLessThan(note.frame.maxY + 4, app.keyboardTop, "The keyboard covers the note")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["Read this one every January." + more].waitForExistence(timeout: 5), "The cursor was not at the end")
        XCTAssertTrue(app.buttons["save"].waitForNonExistence(timeout: 10), "The form did not close")
        app.buttons["Copy"].tap()
        // The simulator's clipboard can take several seconds to answer the first time.
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 15))
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        snap("confirm")
        app.buttons["confirm"].tap()
        waitForCount("7 quotes")
    }

    /// Five times and without a pause, because a swipe that only works most of the time is not good enough.
    func testSwipeFromTheEdgeGoesBack() {
        launch("-demo")
        waitForCount("8 quotes")
        for round in 1...5 {
            rows.firstMatch.tap()
            XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 5))
            swipeFromTheEdge(atHeight: app.frame.midY)
            XCTAssertTrue(app.buttons["Copy"].waitForNonExistence(timeout: 5), "Swipe \(round) did not go back")
            waitForCount("8 quotes")
        }

        // There is nothing behind the list, and trying must not leave the app stuck.
        swipeFromTheEdge(atHeight: app.staticTexts["8 quotes"].frame.midY)
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertTrue(app.buttons["Copy"].exists)
    }

    private func swipeFromTheEdge(atHeight y: CGFloat) {
        let corner = app.coordinate(withNormalizedOffset: .zero)
        corner.withOffset(CGVector(dx: 2, dy: y))
            .press(forDuration: 0.05, thenDragTo: corner.withOffset(CGVector(dx: app.frame.width * 0.9, dy: y)))
    }

    func testManageTags() {
        launch("-demo")
        waitForCount("8 quotes")
        app.buttons["Tags"].firstMatch.tap()
        waitForCount("8 tags")

        app.buttons["tag-work"].tap()
        app.buttons["Merge into another tag"].tap()
        app.buttons["merge-life"].tap()
        snap("merge")
        app.buttons["merge"].tap()
        waitForCount("7 tags")
        XCTAssertEqual(app.buttons["tag-life"].label, "life, 5 quotes")

        app.buttons["tag-reading"].tap()
        write("s", in: "tag-name")
        app.buttons["Purple"].tap()
        app.buttons["save-tag"].tap()
        XCTAssertTrue(app.buttons["tag-readings"].waitForExistence(timeout: 5))

        app.buttons["tag-readings"].tap()
        app.buttons["Delete tag"].tap()
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        app.buttons["confirm"].tap()
        waitForCount("6 tags")
    }

    /// Run once per system appearance. The workflow sets the simulator and names the mode it expects.
    func testScreens() {
        let mode = ProcessInfo.processInfo.environment["APPEARANCE"] ?? "light"
        launch("-demo", "-demo-import")
        waitForCount("8 quotes")
        XCTAssertEqual(isDark(XCUIScreen.main.screenshot()), mode == "dark", "The app does not follow the system")
        snap("\(mode)-1-list")
        app.buttons["chip-stoicism"].tap()
        write("life", in: "search-input")
        snap("\(mode)-2-filtering")
        sleep(1)
        snap("\(mode)-2-search")
        app.buttons["Clear"].tap()
        write("toast", in: "search-input")
        waitForCount("1 of 8 quotes")
        sleep(1)
        snap("\(mode)-2-search-note")
        app.buttons["Clear"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard still covers the quotes")
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 5))
        snap("\(mode)-3-detail")
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 5))
        snap("\(mode)-4-edit")
        app.buttons["Talk"].tap()
        // Three seconds or later, because a slow Mac can miss any one second.
        let isCounting = NSPredicate(format: "label MATCHES 'Listening 0:(0[3-9]|[1-5][0-9])'")
        XCTAssertTrue(app.staticTexts.matching(isCounting).firstMatch.waitForExistence(timeout: 20))
        snap("\(mode)-4-talking")
        app.buttons["Stop without saving"].tap()
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Tags"].firstMatch.tap()
        waitForCount("8 tags")
        snap("\(mode)-5-tags")
        app.buttons["tag-design"].tap()
        XCTAssertTrue(app.buttons["save-tag"].waitForExistence(timeout: 5))
        snap("\(mode)-6-tag")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        openSettings()
        snap("\(mode)-7-settings")
        app.buttons["settings-Export and import"].tap()
        XCTAssertTrue(app.buttons["Import JSON"].waitForExistence(timeout: 5))
        snap("\(mode)-8-transfer")
        app.buttons["Import JSON"].tap()
        waitFor(Self.imported)
        sleep(1)
        snap("\(mode)-8-import")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["settings-Recently Deleted"].tap()
        waitForCount("1 deleted quote")
        snap("\(mode)-9-deleted")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["settings-Save from Safari and Books"].tap()
        XCTAssertTrue(app.staticTexts["Save a quote"].waitForExistence(timeout: 5))
        snap("\(mode)-10-help")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["settings-Widgets"].tap()
        XCTAssertTrue(app.staticTexts["On the Home Screen"].waitForExistence(timeout: 5))
        snap("\(mode)-14-widgets")
        app.swipeUp()
        sleep(1)
        snap("\(mode)-14-widgets-end")

        launch("-demo", "-demo-new")
        XCTAssertTrue(app.buttons["daily-add"].waitForExistence(timeout: 10))
        snap("\(mode)-11-new")
        snapPictures("\(mode)-13-share")
        openSettings()
        app.buttons["settings-Topics"].tap()
        XCTAssertTrue(app.buttons["topic-calm"].waitForExistence(timeout: 5))
        app.buttons["topic-calm"].tap()
        XCTAssertTrue(app.buttons["topic-calm"].isSelected)
        sleep(1)
        snap("\(mode)-12-topics")

        launch("-demo", "-demo-refusing")
        waitForCount("8 quotes")
        app.buttons["daily-favorite"].tap()
        waitForProblem("This favorite could not be changed.")
        sleep(1)
        snap("\(mode)-15-failed-list")
        openQuoteAndFailToChangeIt(works: 1)
        snap("\(mode)-16-failed-quote")

        launch("-demo", "-demo-full")
        let advice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Free up some space'")).firstMatch
        XCTAssertTrue(advice.waitForExistence(timeout: 10))
        snap("\(mode)-17-full")

        launch("-demo", "-demo-unfinished")
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 10))
        snap("\(mode)-18-unfinished-list")
        openForm(with: app.buttons["Add quote"].firstMatch)
        sleep(1)
        snap("\(mode)-19-unfinished-form")
        app.buttons["Start fresh"].tap()
        confirm("Discard this quote?", snapshot: "\(mode)-20-discard")
    }

    /// Changes the favorite until that is turned down, which is the first time or right after one that works.
    private func openQuoteAndFailToChangeIt(works: Int) {
        // At the largest sizes the quote of the day can push the list off the screen.
        if !rows.firstMatch.isHittable { app.swipeUp() }
        rows.firstMatch.tap()
        let star = app.navigationBars.buttons.matching(NSPredicate(format: "label ENDSWITH[c] 'favorite'")).firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        for _ in 0..<works {
            let label = star.label
            star.tap()
            wait(for: [expectation(for: NSPredicate(format: "label != %@", label), evaluatedWith: star)], timeout: 5)
        }
        star.tap()
        waitForProblem("This favorite could not be changed.")
        sleep(1)
    }

    /// Looks at one pixel of bare canvas in the left margin.
    private func isDark(_ screenshot: XCUIScreenshot) -> Bool {
        guard let image = screenshot.image.cgImage,
              let pixel = image.cropping(to: CGRect(x: 6, y: image.height / 2, width: 1, height: 1)),
              let context = CGContext(
                  data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return false }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return context.data!.load(as: UInt8.self) < 64
    }

    func testLargestText() {
        app.launchArguments = Self.large + ["-demo"]
        app.launch()
        waitForCount("8 quotes")
        snap("large-1-list")
        write("toast", in: "search-input")
        waitForCount("1 of 8 quotes")
        // Return closes the keyboard, which covers most of the row at this size.
        field("search-input").typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(rows.firstMatch.label.contains("for my toast"), rows.firstMatch.label)
        snap("large-1-search-note")
        app.buttons["Clear"].tap()
        waitForCount("8 quotes")
        app.buttons["Add quote"].firstMatch.tap()
        // Taller than what the keyboard leaves of the screen.
        write("A friend is a person with whom I may be sincere. Before him I may think aloud. The only way to have a friend is to be one.", in: "quote-input")
        sleep(1)
        snap("large-1-form")
        XCTAssertLessThan(field("quote-input").frame.maxY + 4, app.keyboardTop, "The keyboard covers the words being typed")
        app.buttons["Cancel"].tap()
        confirm("Discard this quote?", snapshot: "large-1-discard")
        waitForCount("8 quotes")
        // At this size the quote of the day can push the list off the screen.
        if !rows.firstMatch.isHittable { app.swipeUp() }
        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["Copy"].waitForExistence(timeout: 5))
        snap("large-2-detail")
        app.buttons["Share"].tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        sleep(1)
        snap("large-3-share")
        XCTAssertGreaterThan(picture.frame.height, 200, "Too small to see")
        XCTAssertTrue(app.buttons["Share image"].isHittable)

        app.launchArguments.append("-demo-refusing")
        app.launch()
        waitForCount("8 quotes")
        openQuoteAndFailToChangeIt(works: 0)
        snap("large-4-failed")
        XCTAssertTrue(app.buttons["Try again"].isHittable)

        app.launchArguments.append("-demo-unfinished")
        app.launch()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 10))
        snap("large-5-unfinished-list")
        XCTAssertTrue(app.buttons["Discard"].isHittable)
        XCTAssertEqual(app.buttons["Continue"].frame.height, app.buttons["Discard"].frame.height, accuracy: 1, "A button breaks its word in two")
        openForm(with: app.buttons["Add quote"].firstMatch)
        sleep(1)
        snap("large-5-unfinished-form")

        app.launchArguments = Self.large + ["-demo", "-demo-import"]
        app.launch()
        waitForCount("8 quotes")
        openTransfer()
        sleep(1)
        snap("large-6-transfer")
        scrollAndTap("Import JSON")
        waitFor(Self.imported)
        sleep(1)
        snap("large-6-import")
        scrollAndTap("Add missing details")
        waitFor("Added details to 3 quotes. 1 still has other details in the file.")
        sleep(1)
        snap("large-6-added")
    }

    private func scrollAndTap(_ button: String) {
        for _ in 0..<5 where !app.buttons[button].isHittable { app.swipeUp() }
        app.buttons[button].tap()
    }

    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
}
