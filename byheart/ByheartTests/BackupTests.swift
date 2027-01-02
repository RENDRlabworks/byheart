import XCTest
@testable import ByheartCore

final class BackupTests: XCTestCase {
    private func quote(_ text: String, id: UUID = UUID(), author: String = "", tags: [String] = [], at time: TimeInterval = 1_700_000_000) -> Backup.Quote {
        Backup.Quote(id: id, text: text, author: author, source: "", page: "", note: "", tags: tags, dateAdded: Date(timeIntervalSince1970: time))
    }

    private func saved(_ quote: Backup.Quote, isDeleted: Bool = false) -> Backup.Saved {
        Backup.Saved(id: quote.id, draft: quote.draft, isDeleted: isDeleted)
    }

    func testRoundTripIsByteForByte() throws {
        let tricky = "Line one\nLine \"two\" \\ / \u{201C}curly\u{201D} \u{1F30A}\ttab caf\u{00E9} cafe\u{301}"
        let first = Backup(
            exportedAt: Date(timeIntervalSince1970: 1_766_000_000.123),
            tags: [.init(name: "unused", color: "cfd3d7"), .init(name: "life", color: "0e8a16")],
            quotes: (0..<200).map { index in
                Backup.Quote(id: UUID(), text: tricky + "\(index)", author: "A", source: "S", page: "xii", note: "n\n\nm", tags: ["life"],
                             dateAdded: Date(timeIntervalSince1970: 1_766_000_000 + Double(index) * 1234.56789), favorite: index % 3 == 0)
            }
        )
        let data = try first.json()
        let second = try Backup(json: data)
        XCTAssertEqual(try second.json(), data)
        XCTAssertEqual(second.quotes.map(\.text), first.quotes.map(\.text))
        XCTAssertEqual(second.quotes.map(\.favorite), first.quotes.map(\.favorite))
        XCTAssertEqual(second.tags, first.tags)
        let plan = second.plan(for: first.quotes.map { saved($0) })
        XCTAssertEqual([plan.new.count, plan.deleted.count, plan.alreadySaved, plan.differences.count], [0, 0, 200, 0])
    }

    /// The file keeps milliseconds, so anything finer must not decide the order.
    func testQuotesSavedInTheSameMillisecondKeepTheirOrder() throws {
        let newer = quote("Newer", id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, at: 1_700_000_000.0002)
        let older = quote("Older", id: UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001")!, at: 1_700_000_000.0001)
        let first = Backup(tags: [], quotes: [newer, older])
        let read = try Backup(json: first.json())
        // Rebuilt the way an export after an import is.
        let second = Backup(exportedAt: first.exportedAt, tags: read.tags, quotes: read.quotes)
        XCTAssertEqual(try second.json(), try first.json())
    }

    func testTimestampsNeverDrift() {
        for index in 0..<20_000 {
            let date = Date(timeIntervalSince1970: -5_000_000 + Double(index) * 98_765.4321)
            let string = Timestamp.string(from: date)
            let back = Timestamp.date(from: string)!
            XCTAssertEqual(Timestamp.string(from: back), string)
            XCTAssertEqual(back.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.0006)
        }
        XCTAssertEqual(Timestamp.string(from: Date(timeIntervalSince1970: 0.007)), "1970-01-01T00:00:00.007Z")
        XCTAssertEqual(Timestamp.date(from: "2024-02-29T10:00:00Z"), Date(timeIntervalSince1970: 1_709_200_800))
        XCTAssertEqual(Timestamp.date(from: "2024-02-29T12:00:00+02:00"), Date(timeIntervalSince1970: 1_709_200_800))
        XCTAssertNil(Timestamp.date(from: "yesterday"))
    }

    func testMinimalFile() throws {
        let backup = try Backup(json: Data(#"{"quotes":[{"text":"Only words"}]}"#.utf8))
        XCTAssertEqual(backup.quotes.map(\.text), ["Only words"])
        XCTAssertEqual(backup.quotes[0].tags, [])
        XCTAssertFalse(backup.quotes[0].favorite)
    }

    func testRejectsOtherFiles() {
        func error(_ json: String) -> Backup.ReadError? {
            do { _ = try Backup(json: Data(json.utf8)); return nil } catch { return error as? Backup.ReadError }
        }
        XCTAssertEqual(error("not json"), .notABackup)
        XCTAssertEqual(error("[]"), .notABackup)
        XCTAssertEqual(error(#"{"tags":[]}"#), .notABackup)
        XCTAssertEqual(error(#"{"quotes":[{"text":"a","dateAdded":"soon"}]}"#), .notABackup)
        XCTAssertEqual(error(#"{"version":2,"quotes":{"new":"shape"}}"#), .newerVersion)
    }

    /// Half a file must not pass for a small one.
    func testRejectsAFileThatWasCutOff() throws {
        let whole = try Backup(tags: [.init(name: "life", color: "0e8a16")], quotes: [quote("One", tags: ["life"]), quote("Two \u{1F30A}")]).json()
        XCTAssertNoThrow(try Backup(json: whole))
        for length in 0..<whole.count {
            XCTAssertThrowsError(try Backup(json: whole.prefix(length)), "\(length) of \(whole.count) bytes") {
                XCTAssertEqual($0 as? Backup.ReadError, .notABackup)
            }
        }
    }

    func testImportSkipsWhatIsAlreadyThere() {
        let known = quote("Known by id"), deleted = quote("Deleted here")
        let twice = [quote("Said twice", at: 2), quote("Said twice!", at: 1)]
        let file = Backup(tags: [], quotes: [known, quote("KNOWN by   words."), deleted, quote("  ")] + twice)
        let plan = file.plan(for: [saved(known), saved(quote("Known by words")), saved(deleted, isDeleted: true)])
        XCTAssertEqual(plan.alreadySaved, 2)
        XCTAssertEqual(plan.deleted, [deleted.id])
        XCTAssertEqual(plan.new.map(\.text), ["Said twice", "Said twice!"])
        XCTAssertEqual(plan.differences.map(\.other), [QuoteDraft(text: "KNOWN by   words.")])
    }

    func testWhatIsDifferentInAFile() throws {
        var here = quote("Words", author: "Ann", tags: ["life", "time"])
        here.page = "12"
        var there = quote("Words", id: here.id, author: " Anne ", tags: ["LIFE", "work"])
        there.source = "A Book"
        there.note = "For Bo"
        let plan = Backup(tags: [], quotes: [there]).plan(for: [saved(here)])
        XCTAssertEqual(plan.alreadySaved, 1)
        let difference = try XCTUnwrap(plan.differences.first)
        XCTAssertEqual(difference.id, here.id)
        XCTAssertEqual(difference.missing, QuoteDraft(source: "A Book", note: "For Bo", tags: ["work"]))
        XCTAssertEqual(difference.other, QuoteDraft(author: "Anne"))

        // What only this phone has is nothing that an import leaves out.
        XCTAssertEqual(Backup(tags: [], quotes: [quote("words!", tags: ["Time"])]).plan(for: [saved(here)]).differences.map(\.missing.tags), [[]])
        XCTAssertEqual(Backup(tags: [], quotes: [quote("Words", tags: ["Time"])]).plan(for: [saved(here)]).differences, [])
    }

    /// It comes back as it was here, which can be less than the file has.
    func testADeletedQuoteIsComparedToo() {
        var there = quote("Words", author: "Ann")
        let here = saved(there, isDeleted: true)
        XCTAssertEqual(Backup(tags: [], quotes: [there]).plan(for: [here]).differences, [])
        there.note = "For Bo"
        // The second time it is no longer deleted.
        let plan = Backup(tags: [], quotes: [there, there]).plan(for: [here])
        XCTAssertEqual(plan.deleted, [there.id])
        XCTAssertEqual(plan.alreadySaved, 1)
        XCTAssertEqual(plan.differences.map(\.missing), [QuoteDraft(note: "For Bo"), QuoteDraft(note: "For Bo")])
    }

    /// The same words can be saved more than once, with other details each time.
    func testRepeatedWordsAreComparedWithTheClosest() {
        let ann = quote("Said twice", author: "Ann", tags: ["life"]), bea = quote("Said twice!", author: "Bea")
        let library = [saved(ann), saved(bea)]
        func differences(_ quote: Backup.Quote) -> [Difference] { Backup(tags: [], quotes: [quote]).plan(for: library).differences }
        XCTAssertEqual(differences(quote("Said twice!", author: "Bea")), [], "One of them has all of it")
        XCTAssertEqual(differences(quote("Said twice", author: "Ann", tags: ["life", "work"])).map(\.id), [ann.id])
        XCTAssertEqual(differences(quote("Said twice!", author: "Bea", tags: ["work"])).map(\.id), [bea.id])
        // The id says which one it was, even when the other is closer by now.
        XCTAssertEqual(differences(quote("Said twice", id: bea.id, author: "Cleo")).map(\.id), [bea.id])
    }

    func testMarkdown() {
        var entry = quote("First *line*\n\n# not a heading", author: "Ann_e", tags: ["life", "time"], at: 1_700_000_000)
        entry.source = "Book"
        entry.page = "12"
        entry.note = "Why it matters"
        let backup = Backup(exportedAt: Date(timeIntervalSince1970: 1_700_000_000), tags: [], quotes: [entry])
        let text = backup.markdown(withNotes: true)
        XCTAssertTrue(text.hasPrefix("# Byheart\n\n1 quote, exported 2023-11-1"))
        XCTAssertTrue(text.contains("> First \\*line\\*\n>\n> \\# not a heading\n\nAnn\\_e, *Book*, p. 12\n\nNote: Why it matters\n\nTags: life, time\n\nAdded 2023-11-1"))
        XCTAssertTrue(text.hasSuffix("\n"))
        XCTAssertEqual(backup.markdown(), text.replacingOccurrences(of: "Note: Why it matters\n\n", with: ""))
        XCTAssertEqual(Backup.escaped("1. one"), "1\\. one")
        XCTAssertEqual(Backup.escaped("1984 was"), "1984 was")
    }
}
