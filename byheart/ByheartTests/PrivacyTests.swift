import ByheartCore
import SwiftData
import SwiftUI
import UserNotifications
import XCTest
@testable import ByheartKit

/// A note is written for nobody else, so it must not leave the library with the quote. Only an export can have it.
@MainActor
final class PrivacyTests: XCTestCase {
    private let secret = "Zanzibar"
    private lazy var quote = QuoteDraft(
        text: "Only connect.", author: "E. M. Forster", source: "Howards End", page: "42", note: "For my \(secret) toast", tags: ["life"]
    )

    func testSharedText() {
        XCTAssertTrue(quote.shareText.contains("Only connect."))
        XCTAssertFalse(quote.shareText.contains(secret))
    }

    /// Nobody can search a picture for words, but without the note it has to be the very same one.
    func testSharedPictures() {
        var without = quote
        without.note = ""
        XCTAssertNotEqual(quote, without)
        for shape in PictureShape.allCases {
            let pictures = [quote, without].map {
                QuotePicture($0, shape: shape, palette: ByheartTheme.system.palette, scheme: .light).image.pngData()
            }
            XCTAssertNotNil(pictures[0])
            XCTAssertEqual(pictures[0], pictures[1], "\(shape)")
        }
    }

    /// JSON is for getting everything back. Markdown may well be for someone else.
    func testExports() throws {
        let container = try ByheartStore.open(.inMemory), library = Library(container.mainContext)
        try library.add(quote)
        let backup = try library.backup()
        XCTAssertTrue(String(decoding: try backup.json(), as: UTF8.self).contains(secret))
        XCTAssertTrue(backup.markdown().contains("Only connect."))
        XCTAssertFalse(backup.markdown().contains(secret))
        XCTAssertTrue(backup.markdown(withNotes: true).contains(secret))
    }

    func testNotificationsAndTheWidget() throws {
        let container = try ByheartStore.open(.inMemory), context = container.mainContext
        XCTAssertTrue(try Library(context).add(quote).note.contains(secret))
        let name = "PrivacyTests"
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        settings.set(DailySource.library.rawValue, forKey: DailyQuote.sourceKey)
        settings.set(true, forKey: DailyQuote.notifiesKey)
        let daily = DailyQuote(defaults: settings) {}
        let morning = try XCTUnwrap(DailyPlan.date(of: 9_000, minutes: 7 * 60))
        daily.refresh(context, now: morning)

        let notifications = try daily.requests(context, now: morning).map(\.content)
        XCTAssertFalse(notifications.isEmpty)
        for content in notifications {
            XCTAssertTrue(content.body.contains("Only connect."))
            for words in [content.title, content.subtitle, content.body, "\(content.userInfo)"] { XCTAssertFalse(words.contains(secret), words) }
        }

        // The widget reads what the app leaves in the shared settings, so none of those may have it.
        let left = settings.dictionaryRepresentation().values.map { value in
            (value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\(value)"
        }
        XCTAssertTrue(left.contains { $0.contains("Only connect.") })
        XCTAssertFalse(left.contains { $0.contains(secret) })
    }
}
