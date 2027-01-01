import ByheartCore
import SwiftData
import XCTest
@testable import ByheartKit

/// What is left after a save that did not work, and whether trying again is safe.
@MainActor
final class RefusedSaveTests: XCTestCase {
    private var container: ModelContainer!
    private var library: Library!

    override func setUp() async throws {
        container = try ByheartStore.open(.inMemory)
        library = Library(container.mainContext)
        try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
        try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
        try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
    }

    override func tearDown() async throws {
        Library.save = { try $0.save() }
    }

    private struct Row: Equatable {
        let text, author: String
        let tags: [String]
        let isFavorite, isDeleted: Bool
    }

    private struct Contents: Equatable {
        let rows: [Row]
        let tags: [String]
    }

    private func contents(of context: ModelContext) throws -> Contents {
        Contents(
            rows: try context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.text)])).map {
                Row(text: $0.text, author: $0.author, tags: $0.sortedTags.map(\.name), isFavorite: $0.isFavorite, isDeleted: $0.dateDeleted != nil)
            },
            tags: try context.fetch(FetchDescriptor<Tag>()).map { "\($0.name) \($0.colorHex)" }.sorted()
        )
    }

    private func quote(_ text: String) throws -> Quote {
        try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Quote>()).first { $0.text == text })
    }

    private func tag(_ name: String) throws -> Tag {
        try XCTUnwrap(try library.tag(named: name))
    }

    /// Makes the change while saving fails, and then twice while it works.
    private func check(_ change: () throws -> Void, line: UInt = #line) throws {
        let context = container.mainContext
        let before = try contents(of: context)
        Library.save = { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertThrowsError(try change(), line: line)
        Library.save = { try $0.save() }
        XCTAssertFalse(context.hasChanges, "Something is still waiting to be saved", line: line)
        XCTAssertEqual(try contents(of: context), before, "The app shows something that was not saved", line: line)
        XCTAssertEqual(try contents(of: ModelContext(container)), before, line: line)

        try change()
        let after = try contents(of: context)
        XCTAssertNotEqual(after, before, "Trying again did nothing", line: line)
        XCTAssertEqual(try contents(of: ModelContext(container)), after, line: line)
        try change()
        XCTAssertEqual(try contents(of: context), after, "Twice is not the same as once", line: line)
    }

    func testAFavorite() throws {
        let quote = try quote("One")
        try check { try library.setFavorite(true, for: quote) }
        XCTAssertTrue(quote.isFavorite)
    }

    func testAStarThatIsOnScreen() throws {
        let quote = try quote("One")
        Library.save = { _ in throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertThrowsError(try library.setFavorite(true, for: quote))
        XCTAssertFalse(quote.isFavorite, "Read before anything is fetched again")
    }

    func testDeletingAndPuttingBack() throws {
        let quote = try quote("Two")
        try check { try library.delete(quote) }
        try check { try library.putBack(quote) }
    }

    func testEmptyingRecentlyDeleted() throws {
        try check { try library.emptyTrash(onlyExpired: false) }
    }

    func testAddingANewQuote() throws {
        let new = CatalogQuote(id: UUID(), text: "Four", author: "Bea", source: "A Book", topics: [])
        try check { try library.add(new, tags: ["life", "calm"]) }
    }

    func testEditing() throws {
        let quote = try quote("Two")
        try check { try library.update(quote, with: QuoteDraft(text: "Two!", author: "Bea", tags: ["life", "calm"])) }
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

    /// The others only act as if saving failed. Here the store itself says no.
    func testAStoreThatCanOnlyBeRead() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        let schema = Schema([Quote.self, Tag.self])
        func open(allowsSave: Bool) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, allowsSave: allowsSave, cloudKitDatabase: .none))
        }
        try autoreleasepool {
            let writable = try open(allowsSave: true)
            try Library(writable.mainContext).add(QuoteDraft(text: "One", tags: ["life"]))
        }
        let locked = try open(allowsSave: false), library = Library(locked.mainContext)
        let before = try contents(of: locked.mainContext)
        let quote = try XCTUnwrap(locked.mainContext.fetch(Library.newestFirst).first)
        let tag = try XCTUnwrap(try library.tag(named: "life"))
        for (name, change) in [
            ("favorite", { try library.setFavorite(true, for: quote) }),
            ("delete", { try library.delete(quote) }),
            ("add", { try library.add(QuoteDraft(text: "Two", tags: ["work"])) }),
            ("delete tag", { try library.delete(tag) }),
        ] as [(String, () throws -> Void)] {
            XCTAssertThrowsError(try change(), name)
            XCTAssertFalse(locked.mainContext.hasChanges, name)
            XCTAssertEqual(try contents(of: locked.mainContext), before, name)
        }
    }
}
