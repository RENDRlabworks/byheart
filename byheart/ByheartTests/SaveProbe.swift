import ByheartCore
import Darwin
import Foundation
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. Does asking for room first keep the library whole on a disk that is really full?
@MainActor
final class SaveProbe: XCTestCase {
    private enum Act: String { case star, bin, add, edit, rename, deleteTag, merge, empty, restore }
    private enum Check: String { case trial, allocate, none }

    private static let disk = URL(filePath: "/private/tmp/full")
    private static let filler = disk.appending(path: "filler")

    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Cat", topics: [])
    private var box: ModelContainer!
    private var file: URL!
    private var usual: (room: @MainActor () throws -> Void, undo: @MainActor (ModelContext) -> Void)!

    override func setUp() async throws {
        usual = (Library.checkRoom, Library.undo)
    }

    override func tearDown() async throws {
        (Library.checkRoom, Library.undo) = usual
        box = nil
        try? FileManager.default.removeItem(at: Self.filler)
    }

    // MARK: The disk

    private func open(_ file: URL) throws -> ModelContainer {
        try ModelContainer(for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    }

    private func clean() throws {
        guard let old = try? FileManager.default.contentsOfDirectory(at: Self.disk, includingPropertiesForKeys: nil) else { throw XCTSkip("No small disk") }
        for file in old where !file.lastPathComponent.hasPrefix(".") { try? FileManager.default.removeItem(at: file) }
    }

    private func start(reopened: Bool) throws {
        try clean()
        file = Self.disk.appending(path: "\(UUID()).store")
        try autoreleasepool {
            box = try open(file)
            let library = Library(box.mainContext)
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
            try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
            if reopened { box = nil }
        }
        if reopened { box = try open(file) }
    }

    /// Writes until not one more byte fits, also after everything has reached the disk, and then gives some of it back.
    private func fill(leaving spare: Int = 0) -> String {
        let file = Darwin.open(Self.filler.path(percentEncoded: false), O_RDWR | O_CREAT | O_APPEND, 0o600)
        guard file >= 0 else { return "could not write there: \(errno)" }
        defer { close(file) }
        let bytes = [UInt8](repeating: 7, count: 1 << 20)
        var total = 0, rounds = 0, reason: Int32 = 0
        while rounds < 8 {
            rounds += 1
            var size = bytes.count, added = 0
            while size > 0 {
                let written = write(file, bytes, size)
                if written > 0 { added += written } else { reason = errno; size /= 2 }
            }
            total += added
            fsync(file)
            if added == 0 { break }
        }
        if spare > 0 {
            ftruncate(file, off_t(total - spare))
            fsync(file)
        }
        return "filled=\(total) reason=\(reason) free=\(free())"
    }

    private func free() -> Int {
        let facts = try? FileManager.default.attributesOfFileSystem(forPath: Self.disk.path(percentEncoded: false))
        return facts?[.systemFreeSize] as? Int ?? -1
    }

    /// The same question without writing anything.
    private static func allocate(_ bytes: Int) throws {
        let path = disk.appending(path: "room").path(percentEncoded: false)
        let file = Darwin.open(path, O_RDWR | O_CREAT, 0o600)
        guard file >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(file); unlink(path) }
        var wish = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: off_t(bytes), fst_bytesalloc: 0)
        if fcntl(file, F_PREALLOCATE, &wish) == -1 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }

    // MARK: What is there

    /// Not buffered, so nothing is lost when the next line ends the process.
    private func say(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data("PROBE \(text)\n".utf8))
    }

    private func name(_ error: any Error) -> String {
        let error = error as NSError
        let sqlite = error.userInfo["NSSQLiteErrorDomain"].map { ",sqlite=\($0)" } ?? ""
        let under = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { ",under=\($0.domain):\($0.code)" } ?? ""
        return "\(error.domain):\(error.code)\(sqlite)\(under),says=\(SaveFailure.text("No.", error))"
    }

    private func outcome(_ change: () throws -> Void) -> String {
        do { try change(); return "ok" } catch { return name(error) }
    }

    private func describe(_ quotes: [Quote]) -> String {
        quotes.map { quote in
            let star = quote.isFavorite ? "*" : "", bin = quote.dateDeleted == nil ? "" : "x"
            return "\(quote.text)\(star)\(bin){\(quote.author)}[\(quote.sortedTags.map(\.name).joined(separator: ","))]"
        }.sorted().joined(separator: " ")
    }

    private func contents(of context: ModelContext) throws -> String {
        let tags = try context.fetch(FetchDescriptor<Tag>()).map(\.name).sorted()
        return "\(describe(try context.fetch(FetchDescriptor<Quote>()))) | \(tags.joined(separator: ","))"
    }

    private func quote(_ text: String, in context: ModelContext) throws -> Quote {
        let all = try context.fetch(FetchDescriptor<Quote>())
        return try XCTUnwrap(all.first { $0.text == text })
    }

    private func make(_ act: Act, in library: Library) throws {
        switch act {
        case .star: try library.setFavorite(true, for: quote("One", in: library.context))
        case .bin: try library.delete(quote("One", in: library.context))
        case .add: try library.add(new, tags: ["life", "calm"])
        case .edit: try library.update(quote("Two", in: library.context), with: QuoteDraft(text: "Two", author: "Bea", tags: ["life", "calm"]))
        case .rename:
            if let tag = try library.tag(named: "work") { try library.update(tag, name: "labour", colorHex: "d73a4a") }
        case .deleteTag:
            if let tag = try library.tag(named: "work") { try library.delete(tag) }
        case .merge:
            if let tag = try library.tag(named: "work"), let life = try library.tag(named: "life") { try library.merge(tag, into: life) }
        case .empty: try library.emptyTrash(onlyExpired: false)
        case .restore: _ = try library.restore(many(1000, "Again"))
        }
    }

    private func many(_ count: Int, _ word: String) -> Backup {
        let words = String(repeating: "words that make this about as long as most quotes are ", count: 4)
        return Backup(
            tags: [Backup.Tag(name: "work", color: "d73a4a"), Backup.Tag(name: "life", color: "1d76db")],
            quotes: (1...count).map { Backup.Quote(id: UUID(), text: "\(word) \($0) \(words)", author: "Someone", source: "A Book", page: "1", note: "", tags: ["work"], dateAdded: .now, favorite: false) }
        )
    }

    // MARK: The questions

    /// With the check: refused twice while the disk is full, nothing lost, and it works once there is room.
    private func refuse(_ act: Act, reopened: Bool) throws {
        try start(reopened: reopened)
        let label = "refuse \(reopened ? "reopened" : "open") \(act.rawValue)"
        let main = box.mainContext, library = Library(main)
        let held = try main.fetch(FetchDescriptor<Quote>()), onScreen = describe(held), before = try contents(of: main)
        Library.checkRoom = { try Library.askForRoom(in: Self.disk) }
        say("\(label) 0 \(fill())")
        for step in 1...2 {
            let said = outcome { try make(act, in: library) }
            let isRight = said != "ok" && describe(held) == onScreen && !main.hasChanges
            let shown = try contents(of: main), fresh = try contents(of: ModelContext(box))
            say("\(label) \(step) \(isRight && shown == before && fresh == before ? "ok" : "WRONG") \(said)")
        }
        try? FileManager.default.removeItem(at: Self.filler)
        let said = outcome { try make(act, in: library) }
        let after = try contents(of: main), fresh = try contents(of: ModelContext(box))
        say("\(label) 3 \(said == "ok" && after != before && fresh == after ? "ok" : "WRONG") \(said) \(after)")
    }

    /// Without the library's own check: which answer would have been right?
    private func leave(_ kilobytes: Int, _ check: Check, _ act: Act) throws {
        try start(reopened: false)
        let library = Library(box.mainContext)
        Library.checkRoom = {}
        Library.undo = { $0.rollback() }
        let filled = fill(leaving: kilobytes * 1000)
        let answer = switch check {
        case .trial: outcome { try Library.askForRoom(in: Self.disk) }
        case .allocate: outcome { try Self.allocate(1_000_000) }
        case .none: "-"
        }
        let left = free()
        say("leave \(kilobytes) \(check.rawValue) \(act.rawValue) \(filled) check=\(answer) left=\(left) save=\(outcome { try make(act, in: library) })")
    }

    /// How much one change adds to the store of a library with 1000 quotes that all have the same tag.
    private func measure(_ act: Act) throws {
        file = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try autoreleasepool {
            box = try open(file)
            let library = Library(box.mainContext)
            _ = try library.restore(many(1000, "Old"))
            for text in ["One", "Two", "Three"] { try library.add(QuoteDraft(text: text, tags: ["work"])) }
            if act == .empty { for quote in try box.mainContext.fetch(Library.newestFirst) { quote.dateDeleted = .now }; try box.mainContext.save() }
            box = nil
        }
        box = try open(file)
        let log = URL(filePath: file.path(percentEncoded: false) + "-wal")
        func size(_ url: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.size] as? Int) ?? 0 }
        let start = size(log), clock = ContinuousClock()
        let time = clock.measure { _ = outcome { try make(act, in: Library(box.mainContext)) } }
        say("measure \(act.rawValue) store=\(size(file)) before=\(start) after=\(size(log)) took=\(time)")
    }

    func test_open_full() throws {
        try start(reopened: false)
        box = nil
        say("launch \(fill())")
        say("launch open=\(outcome { box = try open(file) })")
        guard let box else { return }
        say("launch read=\(outcome { _ = try box.mainContext.fetch(FetchDescriptor<Quote>()) })")
        say("launch look=\(outcome { _ = try contents(of: box.mainContext) })")
    }

    func test_cost_of_the_check() {
        let clock = ContinuousClock()
        for bytes in [1_000_000, 4_000_000] {
            let times = (1...20).map { _ in clock.measure { _ = outcome { try Library.askForRoom(bytes) } } }.sorted()
            say("cost \(bytes) typical=\(times[10]) worst=\(times[19])")
        }
    }

    func test_refuse_open_star() throws { try refuse(.star, reopened: false) }
    func test_refuse_open_bin() throws { try refuse(.bin, reopened: false) }
    func test_refuse_open_add() throws { try refuse(.add, reopened: false) }
    func test_refuse_open_edit() throws { try refuse(.edit, reopened: false) }
    func test_refuse_open_rename() throws { try refuse(.rename, reopened: false) }
    func test_refuse_open_deleteTag() throws { try refuse(.deleteTag, reopened: false) }
    func test_refuse_open_merge() throws { try refuse(.merge, reopened: false) }
    func test_refuse_open_empty() throws { try refuse(.empty, reopened: false) }
    func test_refuse_reopened_star() throws { try refuse(.star, reopened: true) }
    func test_refuse_reopened_bin() throws { try refuse(.bin, reopened: true) }
    func test_refuse_reopened_add() throws { try refuse(.add, reopened: true) }
    func test_refuse_reopened_edit() throws { try refuse(.edit, reopened: true) }
    func test_refuse_reopened_rename() throws { try refuse(.rename, reopened: true) }
    func test_refuse_reopened_deleteTag() throws { try refuse(.deleteTag, reopened: true) }
    func test_refuse_reopened_merge() throws { try refuse(.merge, reopened: true) }
    func test_refuse_reopened_empty() throws { try refuse(.empty, reopened: true) }
    func test_leave_0000_trial_edit() throws { try leave(0, .trial, .edit) }
    func test_leave_0000_trial_star() throws { try leave(0, .trial, .star) }
    func test_leave_0000_trial_deleteTag() throws { try leave(0, .trial, .deleteTag) }
    func test_leave_0000_allocate_edit() throws { try leave(0, .allocate, .edit) }
    func test_leave_0000_none_edit() throws { try leave(0, .none, .edit) }
    func test_leave_0016_trial_edit() throws { try leave(16, .trial, .edit) }
    func test_leave_0016_trial_star() throws { try leave(16, .trial, .star) }
    func test_leave_0016_trial_deleteTag() throws { try leave(16, .trial, .deleteTag) }
    func test_leave_0016_allocate_edit() throws { try leave(16, .allocate, .edit) }
    func test_leave_0016_none_edit() throws { try leave(16, .none, .edit) }
    func test_leave_0064_trial_edit() throws { try leave(64, .trial, .edit) }
    func test_leave_0064_trial_star() throws { try leave(64, .trial, .star) }
    func test_leave_0064_trial_deleteTag() throws { try leave(64, .trial, .deleteTag) }
    func test_leave_0064_allocate_edit() throws { try leave(64, .allocate, .edit) }
    func test_leave_0064_none_edit() throws { try leave(64, .none, .edit) }
    func test_leave_0128_trial_edit() throws { try leave(128, .trial, .edit) }
    func test_leave_0128_trial_star() throws { try leave(128, .trial, .star) }
    func test_leave_0128_trial_deleteTag() throws { try leave(128, .trial, .deleteTag) }
    func test_leave_0128_allocate_edit() throws { try leave(128, .allocate, .edit) }
    func test_leave_0128_none_edit() throws { try leave(128, .none, .edit) }
    func test_leave_0256_trial_edit() throws { try leave(256, .trial, .edit) }
    func test_leave_0256_trial_star() throws { try leave(256, .trial, .star) }
    func test_leave_0256_trial_deleteTag() throws { try leave(256, .trial, .deleteTag) }
    func test_leave_0256_allocate_edit() throws { try leave(256, .allocate, .edit) }
    func test_leave_0256_none_edit() throws { try leave(256, .none, .edit) }
    func test_leave_0512_trial_edit() throws { try leave(512, .trial, .edit) }
    func test_leave_0512_trial_star() throws { try leave(512, .trial, .star) }
    func test_leave_0512_trial_deleteTag() throws { try leave(512, .trial, .deleteTag) }
    func test_leave_0512_allocate_edit() throws { try leave(512, .allocate, .edit) }
    func test_leave_0512_none_edit() throws { try leave(512, .none, .edit) }
    func test_leave_0900_trial_edit() throws { try leave(900, .trial, .edit) }
    func test_leave_0900_trial_star() throws { try leave(900, .trial, .star) }
    func test_leave_0900_trial_deleteTag() throws { try leave(900, .trial, .deleteTag) }
    func test_leave_0900_allocate_edit() throws { try leave(900, .allocate, .edit) }
    func test_leave_0900_none_edit() throws { try leave(900, .none, .edit) }
    func test_leave_1050_trial_edit() throws { try leave(1050, .trial, .edit) }
    func test_leave_1050_trial_star() throws { try leave(1050, .trial, .star) }
    func test_leave_1050_trial_deleteTag() throws { try leave(1050, .trial, .deleteTag) }
    func test_leave_1050_allocate_edit() throws { try leave(1050, .allocate, .edit) }
    func test_leave_1050_none_edit() throws { try leave(1050, .none, .edit) }
    func test_leave_1100_trial_edit() throws { try leave(1100, .trial, .edit) }
    func test_leave_1100_trial_star() throws { try leave(1100, .trial, .star) }
    func test_leave_1100_trial_deleteTag() throws { try leave(1100, .trial, .deleteTag) }
    func test_leave_1100_allocate_edit() throws { try leave(1100, .allocate, .edit) }
    func test_leave_1100_none_edit() throws { try leave(1100, .none, .edit) }
    func test_leave_1300_trial_edit() throws { try leave(1300, .trial, .edit) }
    func test_leave_1300_trial_star() throws { try leave(1300, .trial, .star) }
    func test_leave_1300_trial_deleteTag() throws { try leave(1300, .trial, .deleteTag) }
    func test_leave_1300_allocate_edit() throws { try leave(1300, .allocate, .edit) }
    func test_leave_1300_none_edit() throws { try leave(1300, .none, .edit) }
    func test_leave_1600_trial_edit() throws { try leave(1600, .trial, .edit) }
    func test_leave_1600_trial_star() throws { try leave(1600, .trial, .star) }
    func test_leave_1600_trial_deleteTag() throws { try leave(1600, .trial, .deleteTag) }
    func test_leave_1600_allocate_edit() throws { try leave(1600, .allocate, .edit) }
    func test_leave_1600_none_edit() throws { try leave(1600, .none, .edit) }
    func test_leave_2200_trial_edit() throws { try leave(2200, .trial, .edit) }
    func test_leave_2200_trial_star() throws { try leave(2200, .trial, .star) }
    func test_leave_2200_trial_deleteTag() throws { try leave(2200, .trial, .deleteTag) }
    func test_leave_2200_allocate_edit() throws { try leave(2200, .allocate, .edit) }
    func test_leave_2200_none_edit() throws { try leave(2200, .none, .edit) }
    func test_leave_4600_trial_edit() throws { try leave(4600, .trial, .edit) }
    func test_leave_4600_trial_star() throws { try leave(4600, .trial, .star) }
    func test_leave_4600_trial_deleteTag() throws { try leave(4600, .trial, .deleteTag) }
    func test_leave_4600_allocate_edit() throws { try leave(4600, .allocate, .edit) }
    func test_leave_4600_none_edit() throws { try leave(4600, .none, .edit) }
    func test_measure_star() throws { try measure(.star) }
    func test_measure_edit() throws { try measure(.edit) }
    func test_measure_add() throws { try measure(.add) }
    func test_measure_rename() throws { try measure(.rename) }
    func test_measure_deleteTag() throws { try measure(.deleteTag) }
    func test_measure_merge() throws { try measure(.merge) }
    func test_measure_empty() throws { try measure(.empty) }
    func test_measure_restore() throws { try measure(.restore) }
}
