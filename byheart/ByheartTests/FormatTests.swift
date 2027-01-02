import SQLite3
import SwiftData
import XCTest
@testable import ByheartCore
@testable import ByheartKit

/// An update must never lock anyone out of their quotes. `Fixtures` has the library and the export of earlier builds,
/// and this version has to open all of them with everything in its place.
@MainActor
final class FormatTests: XCTestCase {
    private struct Sample: Equatable {
        let id: UUID
        let draft: QuoteDraft
        let added: Date
        var isFavorite = false
        var deleted: Date?
    }

    private struct Label: Equatable {
        let id: UUID
        let name, color: String
    }

    /// Invented, because this repository is public. Every build there has written exactly these, so never change one.
    /// Newest first.
    private static let samples = [
        Sample(
            id: id(7), draft: QuoteDraft(
                text: "A kettle never argues with the fire.", author: "Odile Marrow", source: "The Kitchen Almanac", page: "12",
                note: "For the first page of the cookbook.\n\nAsk Bo about the drawing \u{1F372}", tags: ["caf\u{E9}", "patience"]
            ),
            added: date("2026-12-24T18:30:00.123Z"), isFavorite: true
        ),
        Sample(
            id: id(6), draft: QuoteDraft(
                text: "\u{201C}Where does the tide go?\u{201D} she asked.\n\u{201C}Home,\u{201D} said the lighthouse. \u{1F30A}",
                author: "Captain Juniper", source: "Letters from the Pier", page: "Chapter 3", tags: ["sea"]
            ),
            added: date("2026-12-20T07:05:09.007Z")
        ),
        Sample(
            id: id(5), draft: QuoteDraft(
                text: "Tomorrow is a drawer that nobody opens.", author: "Odile Marrow", note: "Too sad for the cookbook", tags: ["patience"]
            ),
            added: date("2026-12-11T12:00:00Z"), isFavorite: true, deleted: date("2026-12-28T21:15:30.500Z")
        ),
        // Emoji made of several characters: a family, a flag and a skin tone.
        Sample(
            id: id(4), draft: QuoteDraft(
                text: "Bring everyone. \u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}", author: "Aunt Plum",
                note: "\u{1F1E8}\u{1F1ED} \u{1F44B}\u{1F3FD}", tags: ["for later \u{1F4CC}"]
            ),
            added: date("2026-11-30T23:59:59.999Z")
        ),
        Sample(
            id: id(3), draft: QuoteDraft(
                text: "\u{0427}\u{0430}\u{0439}\u{043D}\u{0438}\u{043A} \u{043D}\u{0435} \u{0441}\u{043F}\u{043E}\u{0440}\u{0438}\u{0442} \u{0441} \u{043E}\u{0433}\u{043D}\u{0451}\u{043C}.\n"
                    + "\u{3084}\u{304B}\u{3093}\u{306F}\u{706B}\u{3068}\u{8A00}\u{3044}\u{4E89}\u{308F}\u{306A}\u{3044}\u{3002}\n"
                    + "\u{0627}\u{0644}\u{0625}\u{0628}\u{0631}\u{064A}\u{0642} \u{0644}\u{0627} \u{064A}\u{062C}\u{0627}\u{062F}\u{0644} \u{0627}\u{0644}\u{0646}\u{0627}\u{0631}."
            ),
            added: date("2026-10-02T04:03:02.001Z")
        ),
        Sample(
            id: id(2), draft: QuoteDraft(text: "Tabs\tand \\ and \"these\" and / are only letters.", source: "Notes on \"Notes\""),
            added: date("2026-02-28T09:10:11.120Z")
        ),
        Sample(id: id(1), draft: QuoteDraft(text: "Only words."), added: date("2025-12-31T23:00:00Z")),
    ]

    /// By name. Nothing uses the last one.
    private static let labels = [
        Label(id: id(101), name: "caf\u{E9}", color: "0e8a16"),
        Label(id: id(102), name: "for later \u{1F4CC}", color: "d93f0b"),
        Label(id: id(103), name: "patience", color: "1d76db"),
        Label(id: id(104), name: "sea", color: "fbca04"),
        Label(id: id(105), name: "unused", color: "cfd3d7"),
    ]

    private static let exported = date("2027-01-02T17:00:00.250Z")

    private static func id(_ number: Int) -> UUID { UUID(uuidString: "B7E4A200-0000-4000-8000-" + String(format: "%012d", number))! }
    private static func date(_ string: String) -> Date { Timestamp.date(from: string)! }

    private func fixtures(_ type: String) throws -> [URL] {
        let files = Bundle(for: FormatTests.self).paths(forResourcesOfType: type, inDirectory: nil)
        XCTAssertFalse(files.isEmpty, "There is no .\(type) file to open")
        return files.map { URL(filePath: $0) }
    }

    func testLibrariesOfEarlierBuildsOpen() throws {
        for file in try fixtures("store") { try check(store: file) }
    }

    func testExportsOfEarlierBuildsOpen() throws {
        for file in try fixtures("json") { try check(json: Data(contentsOf: file), file.lastPathComponent) }
    }

    /// The workflow names a folder where this leaves both files, for `Fixtures` to get them.
    func testThisVersionWritesTheSame() throws {
        let store = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        let json = try autoreleasepool { try write(to: store) }
        try foldIn(store)
        try check(store: store)
        try check(json: json, "This version")

        guard let named = ProcessInfo.processInfo.environment["FIXTURES"] else { return }
        let folder = URL(filePath: named, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(contentsOf: store).write(to: folder.appending(path: "Byheart.store"))
        try json.write(to: folder.appending(path: "Byheart.json"))
    }

    private func open(_ store: URL) throws -> ModelContainer {
        let schema = Schema([Quote.self, Tag.self])
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store, cloudKitDatabase: .none))
    }

    /// Saves the samples, and returns their export.
    private func write(to store: URL) throws -> Data {
        let container = try open(store), context = container.mainContext, library = Library(context)
        for sample in Self.samples.reversed() {
            let quote = try library.add(sample.draft, id: sample.id)
            try library.setFavorite(sample.isFavorite, for: quote)
            quote.dateAdded = sample.added
            if let deleted = sample.deleted { try library.delete(quote, now: deleted) }
        }
        for label in Self.labels {
            let tag = try library.tag(named: label.name) ?? Tag(name: label.name, colorHex: label.color)
            context.insert(tag)
            tag.uuid = label.id
            tag.colorHex = label.color
        }
        try context.save()
        var backup = try library.backup()
        backup.exportedAt = Self.exported
        return try backup.json()
    }

    /// iOS keeps the latest changes in a second file next to the library. This moves them into the library itself.
    private func foldIn(_ store: URL) throws {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(store.path(percentEncoded: false), &database), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(database, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_close(database), SQLITE_OK)
    }

    /// Opens a copy, because opening a library can change its file.
    private func check(store: URL, line: UInt = #line) throws {
        let name = store.lastPathComponent
        let copy = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try FileManager.default.copyItem(at: store, to: copy)
        let container = try open(copy), context = container.mainContext
        let quotes = try context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.dateAdded, order: .reverse)]))
        XCTAssertEqual(quotes.map {
            Sample(id: $0.uuid, draft: $0.draft, added: $0.dateAdded, isFavorite: $0.isFavorite, deleted: $0.dateDeleted)
        }, Self.samples, name, line: line)
        let tags = try context.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.name)]))
        XCTAssertEqual(tags.map { Label(id: $0.uuid, name: $0.name, color: $0.colorHex) }, Self.labels, name, line: line)
        // It is not only there to be read.
        try Library(context).setFavorite(true, for: XCTUnwrap(quotes.last))
    }

    private func check(json: Data, _ name: String, line: UInt = #line) throws {
        let file = try Backup(json: json)
        XCTAssertEqual(file.app, "Byheart", name, line: line)
        XCTAssertEqual(file.version, 1, name, line: line)
        XCTAssertEqual(file.exportedAt, Self.exported, name, line: line)
        XCTAssertEqual(file.tags, Self.labels.map { Backup.Tag(name: $0.name, color: $0.color) }, name, line: line)
        let samples = Self.samples.filter { $0.deleted == nil }
        XCTAssertEqual(file.quotes, samples.map { sample in
            let draft = sample.draft
            return Backup.Quote(
                id: sample.id, text: draft.text, author: draft.author, source: draft.source, page: draft.page, note: draft.note,
                tags: draft.tags, dateAdded: sample.added, favorite: sample.isFavorite
            )
        }, name, line: line)

        let container = try ByheartStore.open(.inMemory), library = Library(container.mainContext)
        XCTAssertEqual(try library.restore(file), .init(added: samples.count, alreadySaved: 0), name, line: line)
        XCTAssertEqual(try library.restore(file), .init(added: 0, alreadySaved: samples.count), name, line: line)
        XCTAssertEqual(try library.backup().quotes, file.quotes, name, line: line)
        XCTAssertEqual(try library.backup().tags, file.tags, name, line: line)
    }
}
