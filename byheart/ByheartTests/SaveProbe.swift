import ByheartCore
import Darwin
import Foundation
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. Does asking for room first keep the library whole on a disk that is really full, or nearly?
@MainActor
final class SaveProbe: XCTestCase {
    private enum Act: String { case star, bin, add, edit, rename, deleteTag, merge, empty, restore }

    private static let disk = URL(filePath: "/private/tmp/full")
    private static let crumb = 100_000

    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Cat", topics: [])
    private var box: ModelContainer!
    private var file: URL!
    private var wasLetThrough: Bool?

    override func tearDown() async throws {
        Library.checkRoom = { try Library.askForRoom() }
        box = nil
        try? clean()
    }

    // MARK: The disk

    private func open(_ file: URL) throws -> ModelContainer {
        try ModelContainer(for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    }

    private func clean(_ start: String = "") throws {
        guard let old = try? FileManager.default.contentsOfDirectory(at: Self.disk, includingPropertiesForKeys: nil) else { throw XCTSkip("No small disk") }
        for file in old where !file.lastPathComponent.hasPrefix(".") && file.lastPathComponent.hasPrefix(start) { try? FileManager.default.removeItem(at: file) }
    }

    private func start(reopened: Bool = false, quotes: Int = 0) throws {
        try clean()
        file = Self.disk.appending(path: "\(UUID()).store")
        Library.checkRoom = { [weak self] in
            self?.wasLetThrough = false
            try Library.askForRoom(in: Self.disk)
            self?.wasLetThrough = true
        }
        try autoreleasepool {
            box = try open(file)
            let library = Library(box.mainContext)
            if quotes > 0 { _ = try library.restore(many(quotes, "Old")) }
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
            try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
            if reopened { box = nil }
        }
        if reopened { box = try open(file) }
    }

    /// Writes one file until nothing more fits, or until only this much is left.
    @discardableResult
    private func write(_ name: String, atMost: Int = .max, until spare: Int = 0) -> (written: Int, reason: Int32) {
        let file = Darwin.open(Self.disk.appending(path: name).path(percentEncoded: false), O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard file >= 0 else { return (0, errno) }
        defer { close(file) }
        let bytes = [UInt8](repeating: 7, count: min(1 << 20, atMost))
        var size = bytes.count, total = 0, reason: Int32 = 0
        while size > 0, total < atMost, spare == 0 || free() > spare {
            let written = Darwin.write(file, bytes, min(size, atMost - total))
            if written > 0 { total += written } else { reason = errno; size /= 2 }
            if spare > 0 { fsync(file) }
        }
        fsync(file)
        return (total, reason)
    }

    /// Fills the disk with one big file and many crumbs, and then takes away as many crumbs as it takes.
    private func fill(leaving kilobytes: Int = 0) -> String {
        write("filler", until: 16_000_000)
        var crumbs = 0, reason: Int32 = 0
        for _ in 1...3 {
            while crumbs < 1000 {
                let (written, why) = write("crumb \(crumbs)", atMost: Self.crumb)
                crumbs += 1
                if written < Self.crumb { reason = why; break }
            }
            sync()
        }
        for index in 0..<min(kilobytes * 1000 / Self.crumb, crumbs) {
            try? FileManager.default.removeItem(at: Self.disk.appending(path: "crumb \(index)"))
        }
        sync()
        usleep(300_000)
        return "crumbs=\(crumbs) reason=\(reason) free=\(free())"
    }

    private func free() -> Int {
        let facts = try? FileManager.default.attributesOfFileSystem(forPath: Self.disk.path(percentEncoded: false))
        return facts?[.systemFreeSize] as? Int ?? -1
    }

    // MARK: What is there

    /// Not buffered, so nothing is lost when the next line ends the process.
    private func say(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data("PROBE \(text)\n".utf8))
    }

    private func name(_ error: any Error) -> String {
        let all = error as NSError
        let sqlite = all.userInfo["NSSQLiteErrorDomain"].map { ",sqlite=\($0)" } ?? ""
        let under = (all.userInfo[NSUnderlyingErrorKey] as? NSError).map { ",under=\($0.domain):\($0.code)" } ?? ""
        return "\(all.domain):\(all.code)\(sqlite)\(under),says=\(SaveFailure.text("No.", error))"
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

    /// Refused twice while the disk is full, with nothing lost, and it works once there is room.
    private func refuse(_ act: Act, reopened: Bool) throws {
        try start(reopened: reopened)
        let label = "refuse \(reopened ? "reopened" : "open") \(act.rawValue)"
        let main = box.mainContext, library = Library(main)
        let held = try main.fetch(FetchDescriptor<Quote>()), onScreen = describe(held), before = try contents(of: main)
        say("\(label) 0 \(fill())")
        for step in 1...2 {
            let said = outcome { try make(act, in: library) }
            let isRight = said.hasSuffix("out of storage.") && describe(held) == onScreen && !main.hasChanges
            let shown = try contents(of: main), fresh = try contents(of: ModelContext(box))
            say("\(label) \(step) \(isRight && shown == before && fresh == before ? "ok" : "WRONG") \(said)")
        }
        try clean("filler")
        try clean("crumb")
        let said = outcome { try make(act, in: library) }
        let after = try contents(of: main), fresh = try contents(of: ModelContext(box))
        say("\(label) 3 \(said == "ok" && after != before && fresh == after ? "ok" : "WRONG") \(said) \(after)")
    }

    /// A change that is let through has to be saved, however little room is left.
    private func leave(_ kilobytes: Int, _ act: Act, quotes: Int = 0, asks: Bool = true) throws {
        try start(quotes: quotes)
        if !asks { Library.checkRoom = {} }
        wasLetThrough = nil
        let main = box.mainContext, before = try contents(of: main), filled = fill(leaving: kilobytes)
        let said = outcome { try make(act, in: Library(main)) }
        let label = "leave \(kilobytes) \(quotes) \(act.rawValue) \(filled) left=\(free()) through=\(wasLetThrough.map { "\($0)" } ?? "unasked") \(said)"
        guard said == "ok" || wasLetThrough == false else { return say("\(label) NOT SAVED") }
        let shown = try contents(of: main), fresh = try contents(of: ModelContext(box))
        say("\(label) \((shown == before) == (said != "ok") && fresh == shown ? "right" : "WRONG")")
    }

    /// What happens when Byheart starts with this much room.
    private func launch(_ kilobytes: Int) throws {
        try start()
        box = nil
        let filled = fill(leaving: kilobytes)
        var words = ""
        let said = outcome { do { box = try open(file) } catch { words = error.localizedDescription; throw error } }
        guard let box else { return say("launch \(kilobytes) \(filled) \(said) words=\(words)") }
        say("launch \(kilobytes) \(filled) \(said) read=\(outcome { _ = try contents(of: box.mainContext) })")
    }

    func test_words() throws {
        say("words plain=\(CocoaError(.fileWriteOutOfSpace).localizedDescription)")
        try start()
        _ = fill()
        do { try Library.askForRoom(in: Self.disk) } catch { say("words file=\(error.localizedDescription)") }
    }

    func test_cost_of_the_check() {
        let clock = ContinuousClock()
        let times = (1...40).map { _ in clock.measure { _ = outcome { try Library.askForRoom() } } }.sorted()
        say("cost typical=\(times[20]) worst=\(times[39])")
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
    func test_leave_0000_add() throws { try leave(0, .add) }
    func test_leave_2000_add() throws { try leave(2000, .add) }
    func test_leave_4500_add() throws { try leave(4500, .add) }
    func test_leave_5000_add() throws { try leave(5000, .add) }
    func test_leave_5200_add() throws { try leave(5200, .add) }
    func test_leave_5400_add() throws { try leave(5400, .add) }
    func test_leave_5600_add() throws { try leave(5600, .add) }
    func test_leave_6000_add() throws { try leave(6000, .add) }
    func test_leave_7000_add() throws { try leave(7000, .add) }
    func test_leave_9000_add() throws { try leave(9000, .add) }
    func test_leave_0000_many_merge() throws { try leave(0, .merge, quotes: 1000) }
    func test_leave_0000_many_restore() throws { try leave(0, .restore, quotes: 1000) }
    func test_leave_2000_many_merge() throws { try leave(2000, .merge, quotes: 1000) }
    func test_leave_2000_many_restore() throws { try leave(2000, .restore, quotes: 1000) }
    func test_leave_4500_many_merge() throws { try leave(4500, .merge, quotes: 1000) }
    func test_leave_4500_many_restore() throws { try leave(4500, .restore, quotes: 1000) }
    func test_leave_5000_many_merge() throws { try leave(5000, .merge, quotes: 1000) }
    func test_leave_5000_many_restore() throws { try leave(5000, .restore, quotes: 1000) }
    func test_leave_5200_many_merge() throws { try leave(5200, .merge, quotes: 1000) }
    func test_leave_5200_many_restore() throws { try leave(5200, .restore, quotes: 1000) }
    func test_leave_5400_many_merge() throws { try leave(5400, .merge, quotes: 1000) }
    func test_leave_5400_many_restore() throws { try leave(5400, .restore, quotes: 1000) }
    func test_leave_5600_many_merge() throws { try leave(5600, .merge, quotes: 1000) }
    func test_leave_5600_many_restore() throws { try leave(5600, .restore, quotes: 1000) }
    func test_leave_6000_many_merge() throws { try leave(6000, .merge, quotes: 1000) }
    func test_leave_6000_many_restore() throws { try leave(6000, .restore, quotes: 1000) }
    func test_leave_7000_many_merge() throws { try leave(7000, .merge, quotes: 1000) }
    func test_leave_7000_many_restore() throws { try leave(7000, .restore, quotes: 1000) }
    func test_leave_9000_many_merge() throws { try leave(9000, .merge, quotes: 1000) }
    func test_leave_9000_many_restore() throws { try leave(9000, .restore, quotes: 1000) }
    func test_leave_0000_unasked() throws { try leave(0, .add, asks: false) }
    func test_leave_0100_unasked() throws { try leave(100, .add, asks: false) }
    func test_leave_0200_unasked() throws { try leave(200, .add, asks: false) }
    func test_leave_0400_unasked() throws { try leave(400, .add, asks: false) }
    func test_leave_0800_unasked() throws { try leave(800, .add, asks: false) }
    func test_leave_1600_unasked() throws { try leave(1600, .add, asks: false) }
    func test_launch_0000() throws { try launch(0) }
    func test_launch_0100() throws { try launch(100) }
    func test_launch_0200() throws { try launch(200) }
    func test_launch_0400() throws { try launch(400) }
    func test_launch_0800() throws { try launch(800) }
    func test_launch_1600() throws { try launch(1600) }
    func test_launch_5000() throws { try launch(5000) }
}
