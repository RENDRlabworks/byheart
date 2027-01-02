import ByheartCore
import SwiftData
import XCTest
@testable import ByheartKit

/// Whatever is in a file, what is already saved stays as it is.
@MainActor
final class ImportTests: XCTestCase {
    private var container: ModelContainer!
    private var library: Library!

    override func setUp() async throws {
        container = try ByheartStore.open(.inMemory)
        library = Library(container.mainContext)
    }

    private func file(_ quotes: [Backup.Quote]) throws -> Backup {
        try Backup(json: Backup(tags: [], quotes: quotes).json())
    }

    private func entry(_ id: UUID = UUID(), _ draft: QuoteDraft) -> Backup.Quote {
        Backup.Quote(
            id: id, text: draft.text, author: draft.author, source: draft.source, page: draft.page, note: draft.note, tags: draft.tags,
            dateAdded: Date(timeIntervalSince1970: 1_700_000_000), favorite: true
        )
    }

    func testAQuoteEditedOnBothSides() throws {
        let quote = try library.add(QuoteDraft(text: "One", author: "Ann", note: "Mine", tags: ["life"]))
        let theirs = QuoteDraft(text: "One", author: "Ann", source: "A Book", page: "12", note: "Theirs", tags: ["work", "life"])
        let result = try library.restore(file([entry(quote.uuid, theirs)]))
        XCTAssertEqual([result.added, result.alreadySaved], [0, 1])
        XCTAssertEqual(result.differences.map(\.missing), [QuoteDraft(source: "A Book", page: "12", tags: ["work"])])
        XCTAssertEqual(result.differences.map(\.other), [QuoteDraft(note: "Theirs")])
        XCTAssertEqual(quote.draft, QuoteDraft(text: "One", author: "Ann", note: "Mine", tags: ["life"]), "An import only adds quotes")

        let left = try library.addMissing(from: result.differences)
        XCTAssertEqual(quote.draft, QuoteDraft(text: "One", author: "Ann", source: "A Book", page: "12", note: "Mine", tags: ["life", "work"]))
        XCTAssertFalse(quote.isFavorite)
        XCTAssertEqual(left.map(\.other), [QuoteDraft(note: "Theirs")])
        XCTAssertEqual(left.map(\.hasMissing), [false])
    }

    func testADeletedQuoteComesBackAsItWasHere() throws {
        let quote = try library.add(QuoteDraft(text: "One", note: "Mine"))
        try library.delete(quote)
        let result = try library.restore(file([entry(quote.uuid, QuoteDraft(text: "One", author: "Ann", note: "Theirs"))]))
        XCTAssertEqual([result.added, result.alreadySaved], [1, 0])
        XCTAssertNil(quote.dateDeleted)
        XCTAssertEqual(quote.draft, QuoteDraft(text: "One", note: "Mine"))
        XCTAssertEqual(try library.addMissing(from: result.differences).map(\.other), [QuoteDraft(note: "Theirs")])
        XCTAssertEqual(quote.draft, QuoteDraft(text: "One", author: "Ann", note: "Mine"))
    }

    /// The list can stay open while a quote changes on another device.
    func testDetailsThatWereFilledInMeanwhile() throws {
        let quote = try library.add(QuoteDraft(text: "One")), gone = try library.add(QuoteDraft(text: "Two"))
        let result = try library.restore(file([
            entry(quote.uuid, QuoteDraft(text: "One", author: "Ann", note: "Theirs")), entry(gone.uuid, QuoteDraft(text: "Two", author: "Bea")),
        ]))
        try library.update(quote, with: QuoteDraft(text: "One", author: "Cleo"))
        try library.delete(gone)
        XCTAssertEqual(try library.addMissing(from: result.differences).map(\.other), [QuoteDraft(author: "Ann")])
        XCTAssertEqual(quote.draft, QuoteDraft(text: "One", author: "Cleo", note: "Theirs"))
        XCTAssertEqual(gone.author, "")
    }

    private struct Row: Equatable {
        var draft: QuoteDraft
        var added: Date
        var isFavorite, isDeleted: Bool
    }

    private func rows() throws -> [UUID: Row] {
        let quotes = try container.mainContext.fetch(FetchDescriptor<Quote>())
        return Dictionary(uniqueKeysWithValues: quotes.map { quote in
            (quote.uuid, Row(draft: quote.draft, added: quote.dateAdded, isFavorite: quote.isFavorite, isDeleted: quote.dateDeleted != nil))
        })
    }

    /// Many small files that are likely to have the same ids and words, one after the other.
    func testNothingIsEverReplaced() throws {
        var random = Numbers(state: 7)
        let ids = (0..<6).map { _ in UUID() }
        func pick(_ choices: [String]) -> String { choices.randomElement(using: &random)! }
        func draft() -> QuoteDraft {
            QuoteDraft(
                text: pick(["One", "one!", "Two", "Three", "Four"]), author: pick(["", "Ann", "Bea"]), source: pick(["", "", "A Book", "Another"]),
                page: pick(["", "12"]), note: pick(["", "Why", "Why not"]), tags: ["a", "A", "b", "c"].filter { _ in Bool.random(using: &random) }
            )
        }
        var (filled, putBack) = (0, 0)
        for round in 0..<200 {
            let saved = try container.mainContext.fetch(Library.newestFirst)
            if let quote = saved.randomElement(using: &random) {
                if round.isMultiple(of: 3) { try library.delete(quote) } else { try library.update(quote, with: draft()) }
            }
            let quotes = (0..<4).map { _ in entry(ids.randomElement(using: &random)!, draft()) }
            let before = try rows()
            let result = try library.restore(file(quotes))
            let after = try rows()
            for (id, was) in before {
                let now = try XCTUnwrap(after[id], "Round \(round) lost a quote")
                XCTAssertEqual(now.draft, was.draft, "Round \(round)")
                XCTAssertEqual(now.added, was.added, "Round \(round)")
                XCTAssertEqual(now.isFavorite, was.isFavorite, "Round \(round)")
                XCTAssertTrue(was.isDeleted || !now.isDeleted, "Round \(round) deleted a quote")
                if was.isDeleted, !now.isDeleted { putBack += 1 }
            }
            XCTAssertEqual(result.added + result.alreadySaved, quotes.count, "Round \(round)")

            let left = try library.addMissing(from: result.differences)
            XCTAssertFalse(left.contains(where: \.hasMissing), "Round \(round)")
            let filledIn = try rows()
            XCTAssertEqual(Set(filledIn.keys), Set(after.keys), "Round \(round)")
            for (id, was) in after {
                let now = try XCTUnwrap(filledIn[id])
                for part in [\QuoteDraft.text, \.author, \.source, \.page, \.note] where !was.draft[keyPath: part].isEmpty {
                    XCTAssertEqual(now.draft[keyPath: part], was.draft[keyPath: part], "Round \(round)")
                }
                XCTAssertTrue(Set(now.draft.tags).isSuperset(of: was.draft.tags), "Round \(round)")
                if now != was { filled += 1 }
                XCTAssertEqual([now.isFavorite, now.isDeleted], [was.isFavorite, was.isDeleted], "Round \(round)")
            }
        }
        // Or the files never had anything to add.
        XCTAssertGreaterThan(filled, 20)
        XCTAssertGreaterThan(putBack, 20)
    }

    /// The same numbers at every run, so a failure can be repeated.
    private struct Numbers: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var number = state
            number = (number ^ (number >> 30)) &* 0xBF58_476D_1CE4_E5B9
            number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
            return number ^ (number >> 31)
        }
    }
}
