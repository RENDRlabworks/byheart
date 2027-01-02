import ByheartCore
import SwiftData
import UIKit
import XCTest
@testable import ByheartKit

@MainActor
final class LibraryTests: XCTestCase {
    private var container: ModelContainer!
    private var library: Library!

    override func setUp() async throws {
        container = try ByheartStore.open(.inMemory)
        library = Library(container.mainContext)
    }

    private var quotes: [Quote] { try! container.mainContext.fetch(Library.newestFirst) }
    private var tags: [Tag] { try! container.mainContext.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.name)])) }

    @discardableResult
    private func add(_ text: String, tags: [String] = []) throws -> Quote {
        try library.add(QuoteDraft(text: text, tags: tags))
    }

    func testAddCleansFieldsAndReusesTags() throws {
        try add("  One \n", tags: ["Life", "life", " "])
        try add("Two", tags: ["LIFE", "work"])
        XCTAssertEqual(quotes.map(\.text), ["Two", "One"])
        XCTAssertEqual(tags.map(\.name), ["Life", "work"])
        XCTAssertNotEqual(tags[0].colorHex, tags[1].colorHex)
        XCTAssertEqual(Library.tagCounts(in: quotes), [tags[0].uuid: 2, tags[1].uuid: 1])
        XCTAssertEqual(library.tagChoices().map(\.name), ["Life", "work"])
    }

    func testEditReplacesTags() throws {
        let quote = try add("One", tags: ["a", "b"])
        try library.update(quote, with: QuoteDraft(text: "One!", author: "Ann", tags: ["b", "c"]))
        XCTAssertEqual(quotes[0].draft, QuoteDraft(text: "One!", author: "Ann", tags: ["b", "c"]))
    }

    func testDuplicateIgnoresPunctuationAndItself() throws {
        let quote = try add("Don\u{2019}t panic!")
        XCTAssertEqual(try library.duplicate(of: "\u{201C}don't  PANIC\u{201D}")?.uuid, quote.uuid)
        XCTAssertNil(try library.duplicate(of: "don't panic", besides: quote))
        XCTAssertNil(try library.duplicate(of: "do panic"))
    }

    func testDeletingAQuoteKeepsItsTags() throws {
        try library.delete(add("One", tags: ["a"]))
        XCTAssertEqual(quotes.count, 0)
        XCTAssertEqual(tags.map(\.name), ["a"])
    }

    func testDeletingATagKeepsItsQuotes() throws {
        try add("One", tags: ["a", "b"])
        try library.delete(tags[0])
        XCTAssertEqual(tags.map(\.name), ["b"])
        XCTAssertEqual(quotes[0].draft.tags, ["b"])
    }

    func testMergeMovesQuotesWithoutRepeats() throws {
        try add("Only a", tags: ["a"])
        try add("Both", tags: ["a", "b"])
        try add("Neither", tags: ["c"])
        try library.merge(tags[0], into: tags[1])
        XCTAssertEqual(tags.map(\.name), ["b", "c"])
        XCTAssertEqual(quotes.map(\.draft.tags), [["c"], ["b"], ["b"]])
    }

    func testRenameAndRecolour() throws {
        try add("One", tags: ["a"])
        try library.update(tags[0], name: " #New  name ", colorHex: "d73a4a")
        XCTAssertEqual(quotes[0].draft.tags, ["New name"])
        XCTAssertEqual(try library.tag(named: "new NAME")?.colorHex, "d73a4a")
    }

    /// What arrives when two offline phones both create the same tag and then sync.
    func testRepeatedTagsFoldIntoTheLowestID() throws {
        let context = container.mainContext
        var copies: [Tag] = []
        for index in 0..<3 {
            let tag = Tag(name: index == 1 ? "LIFE" : "life", colorHex: "0e8a16")
            let quote = Quote()
            context.insert(tag)
            context.insert(quote)
            quote.text = "Quote \(index)"
            quote.tags = [tag]
            copies.append(tag)
        }
        try context.save()
        let survivor = try XCTUnwrap(copies.map(\.uuid).min { $0.uuidString < $1.uuidString })
        try library.mergeRepeatedTags()
        XCTAssertEqual(tags.map(\.uuid), [survivor])
        XCTAssertTrue(quotes.allSatisfy { $0.tags?.map(\.uuid) == [survivor] })
    }

    func testExportAndImportRoundTripIsByteForByte() throws {
        for index in 0..<50 {
            try library.add(QuoteDraft(
                text: "Quote \(index)\n\u{201C}second\u{201D} line \u{1F30A}", author: "Zo\u{EB}", source: "S / \\ \"x\"",
                page: "\(index)", note: "a\n\nb", tags: ["t\(index % 7)", "caf\u{E9}"]
            ))
        }
        try add("Same words")
        try add("Same words")
        try library.update(tags[0], name: "renamed", colorHex: "abcdef")
        try add("gone", tags: ["unused"])
        try library.delete(XCTUnwrap(try library.duplicate(of: "gone")))

        var first = try library.backup()
        first.exportedAt = Date(timeIntervalSince1970: 0)
        let file = try first.json()

        // Kept in a constant: a context does not keep its container alive.
        let other = try ByheartStore.open(.inMemory)
        let fresh = Library(other.mainContext)
        XCTAssertEqual(try fresh.restore(Backup(json: file)), .init(added: 52, alreadySaved: 0))
        var second = try fresh.backup()
        second.exportedAt = first.exportedAt
        XCTAssertEqual(try second.json(), file)

        XCTAssertEqual(try fresh.restore(Backup(json: file)), .init(added: 0, alreadySaved: 52))
        XCTAssertEqual(try fresh.backup().quotes.count, 52)
    }

    func testImportKeepsLocalEditsAndColours() throws {
        let quote = try add("Original", tags: ["a"])
        let file = try library.backup()
        try library.update(quote, with: QuoteDraft(text: "Edited here", tags: ["a"]))
        try library.update(tags[0], name: "a", colorHex: "d73a4a")
        let result = try library.restore(file)
        XCTAssertEqual([result.added, result.alreadySaved], [0, 1])
        XCTAssertEqual(result.differences.map(\.other), [QuoteDraft(text: "Original")])
        XCTAssertEqual(quotes.map(\.text), ["Edited here"])
        XCTAssertEqual(tags.map(\.colorHex), ["d73a4a"])
    }

    func testImportWithBadColourPicksOne() throws {
        let file = Backup(tags: [.init(name: "a", color: "not a colour"), .init(name: "b", color: "#D73A4A")], quotes: [])
        _ = try library.restore(file)
        XCTAssertNotNil(RGB(hex: tags[0].colorHex))
        XCTAssertEqual(tags[1].colorHex, "d73a4a")
    }

    /// The app and the share extension each open the same file with their own container.
    func testAppNoticesQuotesTheExtensionSaved() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        func open() throws -> ModelContainer {
            let schema = Schema([Quote.self, Tag.self])
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        }
        let app = try open(), share = try open()
        try Library(app.mainContext).add(QuoteDraft(text: "From the app", tags: ["a"]))
        XCTAssertFalse(Library(app.mainContext).isBehind(showing: 1))
        try Library(share.mainContext).add(QuoteDraft(text: "From Safari", tags: ["a", "b"]))
        XCTAssertTrue(Library(app.mainContext).isBehind(showing: 1))
        let seen = try app.mainContext.fetch(Library.newestFirst)
        XCTAssertEqual(seen.map(\.text), ["From Safari", "From the app"])
        XCTAssertEqual(seen[0].draft.tags, ["a", "b"])
        XCTAssertEqual(try app.mainContext.fetchCount(FetchDescriptor<Tag>()), 2)
    }

    // MARK: Unfinished quotes

    /// For the time of one test.
    private func drafts() -> DraftStore {
        let drafts = DraftStore(folder: .temporaryDirectory.appending(path: "LibraryTests-\(UUID())", directoryHint: .isDirectory))
        addTeardownBlock { drafts.forgetAll() }
        return drafts
    }

    func testErasingAQuoteForgetsItsUnfinishedEdit() throws {
        let drafts = drafts()
        let quotes = try ["Old", "Recent", "Kept"].map { try add($0) }
        for quote in quotes {
            var edit = UnfinishedQuote(id: quote.uuid, from: quote.draft)
            edit.draft.note = "Half a no"
            try drafts.keep(edit, in: .edit(quote.uuid))
        }
        let ids = quotes.map(\.uuid)
        func isThere() -> [Bool] { ids.map { drafts.quote(in: .edit($0)) != nil } }
        try library.delete(quotes[0], now: .now.addingTimeInterval(-31 * 86_400))
        try library.delete(quotes[1])
        XCTAssertEqual(isThere(), [true, true, true], "It can still be put back")

        Library.save = { _ in throw CocoaError(.fileWriteUnknown) }
        defer { Library.save = { try $0.save() } }
        XCTAssertThrowsError(try library.emptyTrash(onlyExpired: false, drafts: drafts))
        XCTAssertEqual(isThere(), [true, true, true], "Nothing was erased")
        Library.save = { try $0.save() }

        try library.emptyTrash(onlyExpired: true, drafts: drafts)
        XCTAssertEqual(isThere(), [false, true, true])
        try library.emptyTrash(onlyExpired: false, drafts: drafts)
        XCTAssertEqual(isThere(), [false, false, true])
    }

    /// iOS can close the share sheet right after it saved, before it could forget what was typed.
    func testAQuoteLeftInTheShareSheetIsOnlySavedOnce() throws {
        let drafts = drafts()
        XCTAssertNil(library.leftInShareSheet(drafts))
        let left = (1...2).map { number in
            var quote = UnfinishedQuote(from: QuoteDraft(text: "Number \(number)"))
            quote.draft.note = "Half a no"
            return quote
        }
        for (index, quote) in left.enumerated() {
            try drafts.keep(quote, in: .share(quote.id), now: Date(timeIntervalSince1970: Double(index)))
        }
        XCTAssertEqual(library.leftInShareSheet(drafts), left[1], "The latest comes first")
        try library.add(left[1].entry, id: left[1].id)
        XCTAssertEqual(library.leftInShareSheet(drafts), left[0])
        XCTAssertNil(drafts.quote(in: .share(left[1].id)))
        try library.delete(library.add(left[0].entry, id: left[0].id))
        XCTAssertNil(library.leftInShareSheet(drafts), "It was saved, and then deleted on purpose")
    }

    /// The form can still be open in the share sheet after the app saved what was typed there.
    func testTheSameFormIsADuplicateInOtherWordsToo() throws {
        let saved = try add("One")
        XCTAssertNil(try library.duplicate(of: "One and a half"))
        XCTAssertEqual(try library.duplicate(of: "One and a half", id: saved.uuid), saved)
        try library.delete(saved)
        XCTAssertNil(try library.duplicate(of: "One and a half", id: saved.uuid))
    }

    func testFontsShipWithThePackage() {
        Geist.register()
        for face in Geist.allCases { XCTAssertEqual(UIFont(name: face.rawValue, size: 12)?.fontName, face.rawValue) }
    }
}
