import ByheartCore
import SwiftData
import XCTest
@testable import ByheartKit

/// What is left after a save that did not work, and whether trying again is safe.
@MainActor
final class RefusedSaveTests: XCTestCase {
    private var file: URL!
    private var container: ModelContainer!
    private var library: Library!

    override func setUp() async throws {
        // On disk, because a save in memory cannot be made to fail.
        file = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try open()
        try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
        try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
        try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
    }

    override func tearDown() async throws {
        Library.checkRoom = { try Library.askForRoom() }
        Library.save = { try $0.save() }
    }

    private func open(allowsSave: Bool = true) throws {
        container = try ModelContainer(
            for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, allowsSave: allowsSave, cloudKitDatabase: .none)
        )
        library = Library(container.mainContext)
    }

    private struct Row: Equatable {
        let text, author, source: String
        let tags: [String]
        let isFavorite, isDeleted: Bool

        @MainActor
        init(_ quote: Quote) {
            text = quote.text
            author = quote.author
            source = quote.source
            tags = quote.sortedTags.map { "\($0.name) \($0.colorHex)" }
            isFavorite = quote.isFavorite
            isDeleted = quote.dateDeleted != nil
        }
    }

    private struct Contents: Equatable {
        let rows: [Row]
        let tags: [String]
    }

    private func contents(of context: ModelContext) throws -> Contents {
        Contents(
            rows: try context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.text)])).map(Row.init),
            tags: try context.fetch(FetchDescriptor<Tag>()).map { "\($0.name) \($0.colorHex)" }.sorted()
        )
    }

    private func quote(_ text: String) throws -> Quote {
        let quotes = try container.mainContext.fetch(FetchDescriptor<Quote>())
        return try XCTUnwrap(quotes.first { $0.text == text })
    }

    private func tag(_ name: String) throws -> Tag {
        try XCTUnwrap(try library.tag(named: name))
    }

    /// Whether the reminder to export will hear of a change.
    private var isRemembered: Bool { ByheartTheme.defaults.object(forKey: BackupReminder.lastChangeKey) != nil }

    /// Makes the change, which has to fail and leave nothing behind.
    private func checkRefused(_ change: () throws -> Void, line: UInt) throws {
        let context = container.mainContext
        let before = try contents(of: context)
        let onScreen = try context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.text)]))
        ByheartTheme.defaults.removeObject(forKey: BackupReminder.lastChangeKey)
        XCTAssertThrowsError(try change(), line: line)
        XCTAssertFalse(isRemembered, line: line)
        XCTAssertEqual(onScreen.map(Row.init), before.rows, "Still on screen, but not saved", line: line)
        XCTAssertEqual(try contents(of: context), before, "Read again, but not saved", line: line)
        XCTAssertEqual(try contents(of: ModelContext(container)), before, line: line)
        XCTAssertFalse(context.hasChanges, "Something is still waiting to be saved", line: line)
    }

    /// Makes the change on a full disk, then with a save that fails, and then twice when nothing is wrong.
    private func check(isInExport: Bool = true, _ change: () throws -> Void, line: UInt = #line) throws {
        let context = container.mainContext
        let before = try contents(of: context)
        Library.checkRoom = { throw CocoaError(.fileWriteOutOfSpace) }
        try checkRefused(change, line: line)
        Library.checkRoom = { try Library.askForRoom() }
        Library.save = { try $0.failToSave() }
        try checkRefused(change, line: line)
        Library.save = { try $0.save() }

        try change()
        let after = try contents(of: context)
        XCTAssertNotEqual(after, before, "Trying again did nothing", line: line)
        XCTAssertEqual(isRemembered, isInExport, line: line)
        XCTAssertEqual(try contents(of: ModelContext(container)), after, line: line)
        try change()
        XCTAssertEqual(try contents(of: context), after, "Twice is not the same as once", line: line)
    }

    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Bea", source: "A Book", topics: [])
    private let edited = QuoteDraft(text: "Two", author: "Bea", tags: ["life", "calm"])

    func testAFavorite() throws {
        let quote = try quote("One")
        try check { try library.setFavorite(true, for: quote) }
        XCTAssertTrue(quote.isFavorite)
    }

    func testDeletingAndPuttingBack() throws {
        let quote = try quote("Two")
        try check { try library.delete(quote) }
        try check { try library.putBack(quote) }
    }

    func testEmptyingRecentlyDeleted() throws {
        try check(isInExport: false) { try library.emptyTrash(onlyExpired: false) }
    }

    func testAddingANewQuote() throws {
        try check { try library.add(new, tags: ["life", "calm"]) }
    }

    func testEditing() throws {
        let quote = try quote("Two")
        try check { try library.update(quote, with: edited) }
    }

    func testRenamingATag() throws {
        let tag = try tag("work")
        try check { try library.update(tag, name: "labour", colorHex: "d73a4a") }
    }

    func testDeletingATag() throws {
        let tag = try tag("work")
        try check { try library.delete(tag) }
    }

    func testMergingTags() throws {
        let work = try tag("work"), life = try tag("life")
        try check { try library.merge(work, into: life) }
    }

    func testImporting() throws {
        let backup = Backup(
            tags: [Backup.Tag(name: "calm", color: "d73a4a")],
            quotes: [Backup.Quote(id: UUID(), text: "Five", author: "", source: "", page: "", note: "", tags: ["calm", "life"], dateAdded: .now, favorite: true)]
        )
        try check { _ = try library.restore(backup) }
    }

    func testAddingWhatIsMissing() throws {
        let quote = try quote("Two")
        let file = QuoteDraft(text: "Two", author: "Bea", source: "A Book", tags: ["calm"])
        let difference = try XCTUnwrap(Difference(id: quote.uuid, saved: quote.draft, file: file))
        try check { _ = try library.addMissing(from: [difference]) }
        XCTAssertEqual(quote.draft, QuoteDraft(text: "Two", author: "Ann", source: "A Book", tags: ["calm", "work"]))
    }

    /// One after the other, because what the first leaves behind could trip up the next.
    func testAStoreThatCanOnlyBeRead() throws {
        container = nil
        library = nil
        try open(allowsSave: false)
        let one = try quote("One"), two = try quote("Two"), life = try tag("life"), work = try tag("work")
        try checkRefused({ try library.setFavorite(true, for: one) }, line: #line)
        try checkRefused({ try library.delete(one) }, line: #line)
        try checkRefused({ try library.add(new, tags: ["life", "calm"]) }, line: #line)
        try checkRefused({ try library.update(two, with: edited) }, line: #line)
        try checkRefused({ try library.update(work, name: "labour", colorHex: "d73a4a") }, line: #line)
        try checkRefused({ try library.merge(work, into: life) }, line: #line)
        try checkRefused({ try library.delete(work) }, line: #line)
        try checkRefused({ try library.emptyTrash(onlyExpired: false) }, line: #line)
        XCTAssertNil(try library.duplicate(of: "Four"), "A quote that was never saved counts as a duplicate")
    }

    func testAskingForRoomLeavesNothingBehind() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        XCTAssertNoThrow(try Library.askForRoom(in: folder), "A folder that is not there is no full disk")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertNoThrow(try Library.askForRoom(in: folder))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil), [])
    }

    func testWhyALibraryDidNotOpen() {
        let schema = Schema([Quote.self, Tag.self])
        let nowhere = ModelConfiguration(schema: schema, url: URL(filePath: "/nowhere/Byheart.store"), cloudKitDatabase: .none)
        XCTAssertThrowsError(try ByheartStore.open(schema, nowhere)) { XCTAssertFalse(SaveFailure.isOutOfSpace($0), "\($0)") }
        Library.checkRoom = { throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertThrowsError(try ByheartStore.open(schema, nowhere)) { XCTAssertTrue(SaveFailure.isOutOfSpace($0), "\($0)") }
    }

    func testOnlyAReasonThatHelpsIsGiven() {
        func text(_ domain: String, _ code: Int, _ info: [String: Any] = [:]) -> String {
            SaveFailure.text("Not saved.", NSError(domain: domain, code: code, userInfo: info))
        }
        let sqlite = "NSSQLiteErrorDomain", full = "Not saved. Your iPhone is out of storage."
        XCTAssertEqual(text(sqlite, 13), full)
        XCTAssertEqual(text(NSCocoaErrorDomain, 256, [sqlite: 13]), full)
        XCTAssertEqual(text(NSCocoaErrorDomain, 640), full)
        XCTAssertEqual(text(NSCocoaErrorDomain, 512, [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 28)]), full)
        // These come from a store that is read only, and from one whose files could not be written.
        XCTAssertEqual(text(NSCocoaErrorDomain, 513), "Not saved.")
        XCTAssertEqual(text(NSCocoaErrorDomain, 256, [sqlite: 4618]), "Not saved.")
        XCTAssertEqual(text(sqlite, 778), "Not saved.")
    }
}
