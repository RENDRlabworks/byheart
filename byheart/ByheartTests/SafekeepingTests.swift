import ByheartCore
import SwiftData
import UserNotifications
import XCTest
@testable import ByheartKit

/// The library as build 5.2 saved it, before favorites and Recently Deleted.
enum EarlierLibrary {
    @Model
    final class Quote {
        var uuid: UUID = UUID()
        var text: String = ""
        var author: String = ""
        var source: String = ""
        var page: String = ""
        var note: String = ""
        var dateAdded: Date = Date.now
        @Relationship(inverse: \EarlierLibrary.Tag.quotes) var tags: [EarlierLibrary.Tag]? = []

        init(text: String, dateAdded: Date) {
            self.text = text
            self.dateAdded = dateAdded
        }
    }

    @Model
    final class Tag {
        var uuid: UUID = UUID()
        var name: String = ""
        var colorHex: String = ""
        var quotes: [EarlierLibrary.Quote]? = []

        init(name: String, colorHex: String) {
            self.name = name
            self.colorHex = colorHex
        }
    }

    @MainActor
    static func write(to url: URL) throws -> [UUID] {
        let schema = Schema([EarlierLibrary.Quote.self, EarlierLibrary.Tag.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let tag = EarlierLibrary.Tag(name: "life", colorHex: "0e8a16")
        container.mainContext.insert(tag)
        let quotes = (0..<20).map { EarlierLibrary.Quote(text: "Quote \($0)", dateAdded: Date(timeIntervalSince1970: 1_766_000_000 - Double($0) * 60)) }
        for quote in quotes {
            container.mainContext.insert(quote)
            quote.author = "Seneca"
            quote.note = "Note for \(quote.text)"
            quote.tags = [tag]
        }
        try container.mainContext.save()
        return quotes.map(\.uuid)
    }
}

@MainActor
final class SafekeepingTests: XCTestCase {
    private var container: ModelContainer!
    private var library: Library!
    private let now = Date(timeIntervalSince1970: 1_766_000_000)

    override func setUp() async throws {
        container = try ByheartStore.open(.inMemory)
        library = Library(container.mainContext)
    }

    private var quotes: [Quote] { try! container.mainContext.fetch(Library.newestFirst) }
    private var deleted: [Quote] { try! container.mainContext.fetch(Library.recentlyDeleted) }
    private func later(_ days: Double) -> Date { now + days * 86_400 }

    /// What happens to a real library when the app updates.
    func testQuotesFromTheVersionBeforeCarryOver() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        let saved = try autoreleasepool { try EarlierLibrary.write(to: url) }
        let schema = Schema([Quote.self, Tag.self])
        let updated = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let library = Library(updated.mainContext)
        let quotes = try updated.mainContext.fetch(Library.newestFirst)
        XCTAssertEqual(quotes.map(\.uuid), saved)
        XCTAssertEqual(quotes[3].draft, QuoteDraft(text: "Quote 3", author: "Seneca", note: "Note for Quote 3", tags: ["life"]))
        XCTAssertTrue(quotes.allSatisfy { !$0.isFavorite && $0.dateDeleted == nil })

        try library.setFavorite(true, for: quotes[0])
        try library.delete(quotes[1])
        XCTAssertFalse(library.isBehind(showing: 19))
        XCTAssertEqual(try updated.mainContext.fetch(Library.newestFirst).count, 19)
    }

    func testDeletedQuotesCanBePutBack() throws {
        let quote = try library.add(QuoteDraft(text: "One", author: "Ann", tags: ["a"]))
        try library.setFavorite(true, for: quote)
        try library.delete(quote)
        XCTAssertEqual(quotes.count, 0)
        XCTAssertEqual(deleted.map(\.text), ["One"])
        XCTAssertNil(try library.duplicate(of: "One"), "A deleted quote must not get in the way of saving it again")
        XCTAssertFalse(library.isBehind(showing: 0))

        try library.putBack(quote)
        XCTAssertEqual(quotes[0].draft, QuoteDraft(text: "One", author: "Ann", tags: ["a"]))
        XCTAssertTrue(quotes[0].isFavorite)
        XCTAssertEqual(deleted.count, 0)
    }

    func testOnlyQuotesPastTheirTimeAreRemoved() throws {
        for (index, text) in ["Old", "Recent", "Kept"].enumerated() {
            let quote = try library.add(QuoteDraft(text: text))
            if text != "Kept" { try library.delete(quote, now: later(Double(index * 10))) }
        }
        try library.emptyTrash(onlyExpired: true, now: later(29.9))
        XCTAssertEqual(Set(deleted.map(\.text)), ["Old", "Recent"])
        try library.emptyTrash(onlyExpired: true, now: later(30))
        XCTAssertEqual(deleted.map(\.text), ["Recent"])
        try library.emptyTrash(onlyExpired: false, now: later(30))
        XCTAssertEqual(deleted.count, 0)
        XCTAssertEqual(quotes.map(\.text), ["Kept"])
    }

    /// Otherwise a quote would come back with a tag that no longer exists.
    func testTagChangesReachDeletedQuotes() throws {
        let quote = try library.add(QuoteDraft(text: "One", tags: ["a", "b", "c"]))
        try library.delete(quote)
        try library.merge(XCTUnwrap(try library.tag(named: "a")), into: XCTUnwrap(try library.tag(named: "b")))
        try library.delete(XCTUnwrap(try library.tag(named: "c")))
        try library.putBack(quote)
        XCTAssertEqual(quotes[0].draft.tags, ["b"])
    }

    func testExportLeavesOutDeletedQuotesAndImportPutsThemBack() throws {
        let quote = try library.add(QuoteDraft(text: "One"))
        try library.setFavorite(true, for: quote)
        let before = try library.backup()
        try library.delete(quote)
        XCTAssertEqual(try library.backup().quotes.count, 0)

        XCTAssertEqual(try library.restore(before), .init(added: 1, alreadySaved: 0))
        XCTAssertEqual(quotes.map(\.uuid), [quote.uuid])
        XCTAssertEqual(deleted.count, 0)

        let other = try ByheartStore.open(.inMemory)
        _ = try Library(other.mainContext).restore(before)
        XCTAssertEqual(try other.mainContext.fetch(Library.newestFirst).map(\.isFavorite), [true])
    }

    /// The reminder goes by this, so it has to hear of an edit, and nothing else may bring it back.
    func testOnlyWhatAnExportHoldsCountsAsAChange() throws {
        func isRemembered(_ change: () throws -> Void) rethrows -> Bool {
            ByheartTheme.defaults.removeObject(forKey: BackupReminder.lastChangeKey)
            try change()
            return ByheartTheme.defaults.object(forKey: BackupReminder.lastChangeKey) != nil
        }
        let quote = try library.add(QuoteDraft(text: "One", tags: ["a"]))
        XCTAssertTrue(try isRemembered { try library.update(quote, with: QuoteDraft(text: "One", note: "Why", tags: ["a"])) })
        XCTAssertFalse(try isRemembered { try library.update(quote, with: quote.draft) }, "It was saved as it was")
        let tag = try XCTUnwrap(try library.tag(named: "a"))
        XCTAssertTrue(try isRemembered { try library.update(tag, name: "b", colorHex: tag.colorHex) })
        XCTAssertFalse(try isRemembered { try library.update(tag, name: " b", colorHex: tag.colorHex) }, "It was saved as it was")
        let file = try library.backup()
        XCTAssertFalse(try isRemembered { _ = try library.restore(file) }, "All of it was here")
        XCTAssertTrue(try isRemembered { try library.delete(quote) })
        XCTAssertFalse(try isRemembered { try library.emptyTrash(onlyExpired: false) }, "It was not in an export before either")
        XCTAssertTrue(try isRemembered { _ = try library.restore(file) })
    }

    // MARK: Quote of the day

    private func emptySettings() throws -> UserDefaults {
        let name = "SafekeepingTests"
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        settings.set(DailySource.library.rawValue, forKey: DailyQuote.sourceKey)
        return settings
    }

    func testTheSameQuoteAllDayAndInTheNotification() throws {
        for index in 0..<5 { try library.add(QuoteDraft(text: "Quote \(index)", author: "Ann")) }
        let settings = try emptySettings()
        settings.set(true, forKey: DailyQuote.notifiesKey)
        settings.set(20 * 60 + 15, forKey: DailyQuote.minutesKey)
        let calendar = DailyPlan.calendar()
        let morning = try XCTUnwrap(DailyPlan.date(of: 9_000, minutes: 7 * 60, in: calendar))
        let night = try XCTUnwrap(DailyPlan.date(of: 9_000, minutes: 22 * 60, in: calendar))

        let daily = DailyQuote(defaults: settings)
        daily.refresh(container.mainContext, now: morning)
        let today = try XCTUnwrap(daily.today)
        let requests = try daily.requests(container.mainContext, now: morning)
        XCTAssertEqual(requests.count, DailyQuote.daysAhead)
        let first = requests[0]
        XCTAssertEqual(first.content.userInfo[DailyQuote.quoteKey] as? String, today.uuidString)
        XCTAssertEqual(first.content.body, try library.quote(today)?.draft.shareText)
        let moment = try XCTUnwrap(first.trigger as? UNCalendarNotificationTrigger).dateComponents
        XCTAssertEqual([moment.hour, moment.minute], [20, 15])

        // Opened again later, by a fresh copy of the app.
        let reopened = DailyQuote(defaults: settings)
        reopened.refresh(container.mainContext, now: night)
        XCTAssertEqual(reopened.today, today)
        XCTAssertEqual(try reopened.requests(container.mainContext, now: night).count, DailyQuote.daysAhead - 1, "Today's time has passed")

        settings.set(false, forKey: DailyQuote.notifiesKey)
        XCTAssertEqual(try daily.requests(container.mainContext, now: morning).count, 0)
    }

    func testADeletedQuoteIsNeverTheQuoteOfTheDay() throws {
        for index in 0..<3 { try library.add(QuoteDraft(text: "Quote \(index)")) }
        let settings = try emptySettings()
        settings.set(true, forKey: DailyQuote.notifiesKey)
        let daily = DailyQuote(defaults: settings)
        daily.refresh(container.mainContext, now: now)
        let gone = try XCTUnwrap(daily.today)
        try library.delete(XCTUnwrap(try library.quote(gone)))
        daily.refresh(container.mainContext, now: now)
        XCTAssertNotNil(daily.today)
        XCTAssertNotEqual(daily.today, gone)
        XCTAssertFalse(try daily.requests(container.mainContext, now: now).contains { $0.content.userInfo[DailyQuote.quoteKey] as? String == gone.uuidString })
    }

    /// The widget reads what the app left, so that has to follow every change, and iOS only draws a widget so often.
    func testTheWidgetShowsTheSameQuotes() throws {
        for index in 0..<5 { try library.add(QuoteDraft(text: "Quote \(index)", author: "Ann", source: "Letters")) }
        let settings = try emptySettings()
        XCTAssertNil(DailyPages.saved(in: settings))
        var changes = 0
        let daily = DailyQuote(defaults: settings) { changes += 1 }
        func page(_ day: Int = 0) throws -> DailyPage {
            try XCTUnwrap(DailyPages.saved(in: settings)?.page(on: DailyPlan.day(of: now) + day))
        }
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(DailyPages.saved(in: settings)?.pages.count, DailyQuote.daysAhead)
        let first = try page()
        XCTAssertEqual(first.id, daily.today)
        XCTAssertEqual([first.author, first.source], ["Ann", "Letters"])

        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(changes, 1, "Nothing changed")
        let quote = try XCTUnwrap(try library.quote(first.id))
        try library.update(quote, with: QuoteDraft(text: "Better words", author: "Ann"))
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(try page(), DailyPage(id: first.id, text: "Better words", author: "Ann"))

        try library.delete(quote)
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(try page().id, daily.today)
        XCTAssertFalse(try XCTUnwrap(DailyPages.saved(in: settings)).pages.contains { $0.id == first.id })

        // Tomorrow, whether or not the app was opened in the meantime.
        let tomorrow = try page(1).id
        daily.refresh(container.mainContext, now: now + 86_400)
        XCTAssertEqual(daily.today, tomorrow)
        XCTAssertEqual(try page(1).id, tomorrow)
    }

    private var collection: Catalog {
        Catalog(version: 1, topics: [.init(id: "time", name: "Time"), .init(id: "work", name: "Work")], quotes: (0..<12).map {
            CatalogQuote(id: UUID(), text: "New quote \($0)", author: "Seneca", topics: [$0 < 6 ? "time" : "work"])
        })
    }

    func testANewQuoteCanBeAdded() throws {
        let settings = try emptySettings()
        settings.removeObject(forKey: DailyQuote.sourceKey)
        settings.set(true, forKey: DailyQuote.notifiesKey)
        try library.add(QuoteDraft(text: "Mine"))
        let daily = DailyQuote(defaults: settings, catalog: collection)
        daily.refresh(container.mainContext, now: now)
        let new = try XCTUnwrap(daily.today.flatMap(daily.catalog.quote), "New quotes are what you get at first")
        XCTAssertEqual(try daily.requests(container.mainContext, now: now).last?.content.title, "Quote of the day")

        let added = try library.add(new, tags: ["time"])
        XCTAssertEqual(added.uuid, new.id)
        XCTAssertEqual(added.sortedTags.map(\.name), ["time"])
        XCTAssertEqual(try library.add(new, tags: ["time"]).persistentModelID, added.persistentModelID, "Adding twice changes nothing")
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(daily.today, new.id, "It stays for the rest of the day")
        daily.refresh(container.mainContext, now: now + 86_400)
        XCTAssertNotEqual(daily.today, new.id, "And is not offered again")

        try library.delete(added)
        for day in 2..<13 {
            daily.refresh(container.mainContext, now: now + Double(day) * 86_400)
            XCTAssertNotEqual(daily.today, new.id, "A deleted quote was offered again")
        }
        XCTAssertNil(try library.add(new, tags: []).dateDeleted)
        XCTAssertEqual(try container.mainContext.fetchCount(Library.newestFirst), 2, "It came back instead of being added again")
    }

    /// New quotes with a daily notification, and today's quote already added to the library.
    private func addTodaysQuote(from catalog: Catalog) throws -> (daily: DailyQuote, settings: UserDefaults, added: Quote) {
        let settings = try emptySettings()
        settings.set(DailySource.new.rawValue, forKey: DailyQuote.sourceKey)
        settings.set(true, forKey: DailyQuote.notifiesKey)
        let daily = DailyQuote(defaults: settings, catalog: catalog)
        daily.refresh(container.mainContext, now: now)
        let added = try library.add(XCTUnwrap(daily.today.flatMap(catalog.quote)), tags: [])
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(daily.today, added.uuid, "It stays for the rest of the day")
        return (daily, settings, added)
    }

    /// Every quote that waits for the widget or as a notification.
    private func waiting(_ daily: DailyQuote, _ settings: UserDefaults) throws -> Set<UUID> {
        let pages = try XCTUnwrap(DailyPages.saved(in: settings)).pages.map(\.id)
        let notified = try daily.requests(container.mainContext, now: now).compactMap {
            ($0.content.userInfo[DailyQuote.quoteKey] as? String).flatMap(UUID.init(uuidString:))
        }
        return Set(pages + notified)
    }

    func testANewQuoteDeletedTheSameDayIsGone() throws {
        let (daily, settings, added) = try addTodaysQuote(from: collection)
        XCTAssertTrue(try waiting(daily, settings).contains(added.uuid))

        try library.delete(added)
        daily.refresh(container.mainContext, now: now)
        let next = try XCTUnwrap(daily.today, "Another quote takes its place")
        XCTAssertNotEqual(next, added.uuid, "A deleted quote was offered again")
        XCTAssertEqual(try waiting(daily, settings), Set(daily.catalog.quotes.map(\.id)).subtracting([added.uuid]))

        try library.putBack(added)
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(daily.today, next, "The day keeps its quote")
        XCTAssertFalse(try waiting(daily, settings).contains(added.uuid), "It is in the library, so it is not new")
        XCTAssertEqual(try container.mainContext.fetch(Library.newestFirst).map(\.uuid), [added.uuid], "It came back once")
    }

    func testTheOnlyNewQuoteDeletedTheSameDayLeavesNothing() throws {
        let only = Catalog(version: 1, topics: [.init(id: "time", name: "Time")], quotes: [
            CatalogQuote(id: UUID(), text: "The only one", author: "Seneca", topics: ["time"]),
        ])
        let (daily, settings, added) = try addTodaysQuote(from: only)
        try library.delete(added)
        daily.refresh(container.mainContext, now: now)
        XCTAssertNil(daily.today)
        XCTAssertEqual(try waiting(daily, settings), [])
    }

    func testAQuoteErasedTheSameDayWaitsForAllOthers() throws {
        let (daily, _, added) = try addTodaysQuote(from: collection)
        let id = added.uuid
        try library.delete(added)
        daily.refresh(container.mainContext, now: now)
        try library.emptyTrash(onlyExpired: false)
        // The other eleven come first.
        for day in 0..<11 {
            daily.refresh(container.mainContext, now: now + Double(day) * 86_400)
            XCTAssertNotEqual(daily.today, id, "An erased quote came back before the others had a turn")
        }
    }

    func testTopicsAndAnother() throws {
        let settings = try emptySettings()
        settings.set(DailySource.new.rawValue, forKey: DailyQuote.sourceKey)
        settings.set("work", forKey: DailyQuote.topicsKey)
        let daily = DailyQuote(defaults: settings, catalog: collection)
        daily.refresh(container.mainContext, now: now)
        var seen: Set<UUID> = []
        for _ in 0..<6 {
            let new = try XCTUnwrap(daily.today.flatMap(daily.catalog.quote))
            XCTAssertEqual(new.topics, ["work"])
            XCTAssertTrue(seen.insert(new.id).inserted, "The same quote again before the others")
            daily.showAnother(container.mainContext, now: now)
        }
        settings.set("time", forKey: DailyQuote.topicsKey)
        daily.refresh(container.mainContext, now: now)
        XCTAssertEqual(daily.today.flatMap(daily.catalog.quote)?.topics, ["time"], "Other topics count at once")
    }

    func testTheCollectionIsInTheApp() throws {
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(Catalog.shipped).quotes.count, 200)
    }
}
