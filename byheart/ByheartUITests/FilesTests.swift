import XCTest

/// Exports to the real Files app, then imports that file into an empty library, as on a new phone.
@MainActor
final class FilesTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testAnExportBringsEverythingBack() {
        app.launchArguments = ["-demo", "-demo-backup-due"]
        app.launch()
        openTransfer()
        XCTAssertTrue(app.staticTexts["No JSON export yet."].exists)
        app.buttons["Export JSON"].tap()
        tap(app.cells.matching(NSPredicate(format: "label == 'Save to Files'")).firstMatch)
        tap(app.navigationBars.buttons["Save"])
        // From an earlier run on the same simulator.
        let replace = app.buttons["Replace"]
        if replace.waitForExistence(timeout: 5) { replace.tap() }
        let done = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last JSON export'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 60), "The export was not noticed")
        record("files-1-exported")

        app.terminate()
        app.launchArguments = ["-demo-empty"]
        app.launch()
        openTransfer()
        app.buttons["Import JSON"].tap()
        pickTheExport()
        XCTAssertTrue(app.staticTexts["Imported 8 quotes."].waitForExistence(timeout: 30), "The file was not imported")
        record("files-3-imported")
        app.buttons["Back"].firstMatch.tap()
        app.buttons["Back"].firstMatch.tap()
        let rows = app.buttons.matching(identifier: "quote-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["8 quotes"].exists)
        let row = rows.matching(NSPredicate(format: "label CONTAINS 'short space of time' AND label CONTAINS 'stoicism'")).firstMatch
        XCTAssertTrue(row.exists, "The tags are gone")
        row.tap()
        XCTAssertTrue(app.staticTexts["Read this one every January."].waitForExistence(timeout: 5), "The note is gone")
        XCTAssertTrue(app.buttons["Remove favorite"].exists, "The favorite is gone")
        record("files-4-back")
    }

    private func openTransfer() {
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 20))
        app.buttons["Settings"].firstMatch.tap()
        app.buttons["settings-Export and import"].tap()
        XCTAssertTrue(app.buttons["Import JSON"].waitForExistence(timeout: 5))
    }

    /// Files opens with what was used last, which is not always up to date. So this goes to the folder.
    private func pickTheExport() {
        tap(app.buttons["Browse"].firstMatch)
        let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Byheart ' AND label CONTAINS 'json'")).firstMatch
        let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'On My iPhone'")).firstMatch
        for _ in 0..<30 where !file.exists && !folder.exists { sleep(1) }
        if !file.exists { tap(folder) }
        XCTAssertTrue(file.waitForExistence(timeout: 30), "The export is not in Files")
        sleep(1)
        record("files-2-pick")
        tap(file)
    }

    /// Files is another app inside this one, and can need most of a minute to appear the first time.
    private func tap(_ element: XCUIElement) {
        let isShown = expectation(for: NSPredicate(format: "exists == 1 AND hittable == 1"), evaluatedWith: element)
        wait(for: [isShown], timeout: 90)
        element.tap()
    }

    private func record(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
