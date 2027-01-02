import ByheartCore
import XCTest

/// What is kept of a form that nobody got to save.
final class DraftTests: XCTestCase {
    private let folder = URL.temporaryDirectory.appending(path: "DraftTests-\(UUID())", directoryHint: .isDirectory)
    private lazy var drafts = DraftStore(folder: folder)
    private let saved = QuoteDraft(
        text: "Only connect.", author: "E. M. Forster", source: "Howards End", page: "42", note: "For Ann", tags: ["life", "work"]
    )

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func unfinished(_ text: String = "Half a sen", tag: String = "") -> UnfinishedQuote {
        var quote = UnfinishedQuote()
        quote.draft.text = text
        quote.typedTag = tag
        return quote
    }

    // MARK: What counts as a change

    func testAnUntouchedFormHasNothingToLose() {
        XCTAssertFalse(UnfinishedQuote().isChanged)
        XCTAssertFalse(UnfinishedQuote(from: saved).isChanged)
        // Sent by another app with the white space around it.
        XCTAssertFalse(UnfinishedQuote(from: QuoteDraft(text: "  Only connect. \n")).isChanged)
        XCTAssertFalse(unfinished(" \n", tag: " ,").isChanged, "Saving this would store nothing")
    }

    func testEveryBoxCounts() {
        for part in [\QuoteDraft.text, \.author, \.source, \.page, \.note] {
            var quote = UnfinishedQuote(from: saved)
            quote.draft[keyPath: part] += "!"
            XCTAssertTrue(quote.isChanged)
            quote.draft[keyPath: part] = ""
            XCTAssertTrue(quote.isChanged, "Emptying a box is a change too")
        }
        var quote = UnfinishedQuote(from: saved)
        quote.draft.tags = ["life"]
        XCTAssertTrue(quote.isChanged)
        quote.draft.tags = saved.tags
        quote.typedTag = "ca"
        XCTAssertTrue(quote.isChanged)
    }

    func testAHalfTypedTagIsSavedWithTheRest() {
        var quote = UnfinishedQuote(from: saved)
        quote.typedTag = "calm, Life,wa"
        XCTAssertEqual(quote.entry.tags, ["life", "work", "calm", "wa"])
        quote.draft.text = " Only connect! "
        XCTAssertEqual(quote.entry.text, "Only connect!")
    }

    // MARK: Keeping it

    func testEverythingComesBack() throws {
        var quote = UnfinishedQuote(id: UUID(), from: saved)
        quote.draft = QuoteDraft(
            text: "Il faut cultiver\nnotre jardin. \u{1F30A} ", author: "Zo\u{EB}", source: "\"S\" / \\", page: "V.20", note: "a\n\nb", tags: ["fran\u{E7}ais"]
        )
        quote.typedTag = "wor"
        try drafts.keep(quote, in: .new)
        XCTAssertEqual(DraftStore(folder: folder).quote(in: .new), quote)
    }

    func testEachFormHasItsOwnPlace() throws {
        let edited = UUID(), shared = UUID()
        let places: [DraftStore.Place] = [.new, .edit(edited), .edit(shared), .share(shared), .share(edited)]
        for (index, place) in places.enumerated() { try drafts.keep(unfinished("Number \(index)"), in: place) }
        XCTAssertEqual(places.map { drafts.quote(in: $0)?.draft.text }, (0..<5).map { "Number \($0)" })

        drafts.forget(.edit(shared))
        XCTAssertEqual(places.map { drafts.quote(in: $0) != nil }, [true, true, false, true, true])
        drafts.forget(.edit(shared))
        drafts.forgetAll()
        XCTAssertEqual(places.compactMap { drafts.quote(in: $0) }, [])
    }

    func testTheLatestVersionWins() throws {
        try drafts.keep(unfinished("Half a sen"), in: .new)
        try drafts.keep(unfinished("Half"), in: .new)
        XCTAssertEqual(drafts.quote(in: .new)?.draft.text, "Half")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
    }

    func testADamagedFileIsNoDraft() throws {
        try drafts.keep(unfinished(), in: .new)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let whole = try Data(contentsOf: file)
        for damaged in [Data(), whole.dropLast(20), Data("null".utf8), Data("[]".utf8)] {
            try damaged.write(to: file)
            XCTAssertNil(drafts.quote(in: .new))
        }
        try drafts.keep(unfinished("Again"), in: .new)
        XCTAssertEqual(drafts.quote(in: .new)?.draft.text, "Again")
    }

    /// A file from this version, which every later one has to open. Somebody can update the app in the middle of a quote.
    func testAFileFromTheFirstVersionStillOpens() throws {
        let id = try XCTUnwrap(UUID(uuidString: "6A0F4C5E-3B1D-4E0A-9C55-0D2B7C8E9F10"))
        let file = """
        {"date":820000000,"quote":{"id":"\(id)","typedTag":"ca",\
        "draft":{"text":"Only con","author":"E","source":"H","page":"4","note":"N","tags":["life"]},\
        "original":{"text":"Only","author":"","source":"","page":"","note":"","tags":[]}}}
        """
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(file.utf8).write(to: folder.appending(path: "edit-\(id).json"))
        var expected = UnfinishedQuote(id: id, from: QuoteDraft(text: "Only"))
        expected.draft = QuoteDraft(text: "Only con", author: "E", source: "H", page: "4", note: "N", tags: ["life"])
        expected.typedTag = "ca"
        XCTAssertEqual(drafts.quote(in: .edit(id)), expected)
    }

    /// The form goes on without its safety net.
    func testWithoutAFolderNothingIsKept() throws {
        let nowhere = DraftStore(folder: nil)
        XCTAssertNoThrow(try nowhere.keep(unfinished(), in: .new))
        XCTAssertNil(nowhere.quote(in: .new))
        XCTAssertEqual(nowhere.leftInShareSheet(), [])
        nowhere.forget(.new)
        nowhere.forgetAll()
        // Nothing can be a folder inside a file.
        try drafts.keep(unfinished(), in: .new)
        XCTAssertThrowsError(try DraftStore(folder: folder.appending(path: "new.json/Drafts")).keep(unfinished(), in: .new))
    }

    func testOnlyTheShareSheetLeavesQuotesForTheApp() throws {
        XCTAssertEqual(drafts.leftInShareSheet(), [])
        try drafts.keep(unfinished("In the app"), in: .new)
        try drafts.keep(unfinished("An edit"), in: .edit(UUID()))
        XCTAssertEqual(drafts.leftInShareSheet(), [])

        let quotes = ["First", "Second", "Third"].map { unfinished($0) }
        for (index, quote) in quotes.enumerated() {
            try drafts.keep(quote, in: .share(quote.id), now: Date(timeIntervalSince1970: Double(index)))
        }
        XCTAssertEqual(drafts.leftInShareSheet().map(\.draft.text), ["Third", "Second", "First"], "The latest comes first")
        drafts.forget(.share(quotes[2].id))
        try Data("{".utf8).write(to: folder.appending(path: "share-\(quotes[1].id).json"))
        XCTAssertEqual(drafts.leftInShareSheet(), [quotes[0]])
    }

    // MARK: When the quote changes in the meantime

    func testChangesToOtherPartsGoTogether() {
        var edit = UnfinishedQuote(from: saved)
        edit.draft.note = "For Ann's wedding"
        edit.draft.tags = ["life", "toasts"]
        var now = saved
        now.author = "Forster"
        now.tags = ["labour", "life"]
        XCTAssertTrue(edit.follow(now))
        XCTAssertEqual(edit.draft, QuoteDraft(
            text: "Only connect.", author: "Forster", source: "Howards End", page: "42", note: "For Ann's wedding", tags: ["labour", "life", "toasts"]
        ))
        XCTAssertTrue(edit.isChanged)
        edit.draft = now
        XCTAssertFalse(edit.isChanged, "It should start from the quote as it is now")
    }

    func testNothingChangesWhenTheQuoteIsTheSame() {
        var edit = UnfinishedQuote(from: saved)
        edit.draft.text = "Only"
        edit.draft.tags = ["work", "calm"]
        edit.typedTag = "ca"
        let before = edit
        XCTAssertTrue(edit.follow(saved))
        XCTAssertEqual(edit, before)
    }

    func testTwoChangesInTheSamePlaceNeedAPerson() {
        var edit = UnfinishedQuote(from: saved)
        edit.draft.note = "Mine"
        var now = saved
        now.note = "Theirs"
        now.page = "43"
        XCTAssertFalse(edit.follow(now))
        XCTAssertEqual(edit.draft.note, "Mine", "The change that is not saved anywhere else has to stay")
        XCTAssertEqual(edit.draft.page, "43")
        XCTAssertFalse(edit.follow(now), "The next time it has to say so again")
        XCTAssertTrue(edit.isChanged)
        edit.draft.note = "Theirs "
        XCTAssertTrue(edit.follow(now))
        XCTAssertFalse(edit.isChanged, "Now both say the same")
    }

    func testAddingTheSameTagInBothPlacesMakesOne() {
        var edit = UnfinishedQuote(from: saved)
        edit.draft.tags += ["Caf\u{E9}"]
        var now = saved
        now.tags += ["cafe"]
        XCTAssertTrue(edit.follow(now))
        XCTAssertEqual(edit.draft.tags, ["life", "work", "cafe"])
        XCTAssertFalse(edit.isChanged)
    }

    /// The app can be closed right after it saved, before it forgot the draft.
    func testAnEditThatWasSavedIsNoChange() {
        var edit = UnfinishedQuote(from: saved)
        edit.draft.text = " Only connect! \n"
        edit.draft.note = ""
        edit.draft.tags = ["work"]
        edit.typedTag = "calm"
        var now = edit.entry
        now.tags = ["calm", "work"]
        XCTAssertTrue(edit.follow(now))
        XCTAssertFalse(edit.isChanged)
    }
}
