import ByheartCore
import Foundation
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. Which part of the way back does the work after a save that really failed?
@MainActor
final class SaveProbe: XCTestCase {
    private enum Way: String {
        case plain, read, readTwice, look, lookRead, hasRead, process, processRead
        case lookFirst, lookFirstRead, processFirstRead, lookAfter, twice, all

        @MainActor var before: @MainActor (ModelContext) -> Void {
            switch self {
            case .lookFirst, .lookFirstRead, .all: Library.look
            case .processFirstRead: { $0.processPendingChanges() }
            default: { _ in }
            }
        }

        @MainActor var undo: @MainActor (ModelContext) -> Void {
            switch self {
            case .plain, .lookFirst: { $0.rollback() }
            case .read, .lookFirstRead, .processFirstRead: { $0.rollback(); Library.read($0) }
            case .readTwice: { $0.rollback(); Library.read($0); Library.read($0) }
            case .look: { Library.look($0); $0.rollback() }
            case .lookRead, .all: { Library.look($0); $0.rollback(); Library.read($0) }
            case .hasRead: { _ = $0.hasChanges; $0.rollback(); Library.read($0) }
            case .process: { $0.processPendingChanges(); $0.rollback() }
            case .processRead: { $0.processPendingChanges(); $0.rollback(); Library.read($0) }
            case .lookAfter: { $0.rollback(); Library.look($0); Library.read($0) }
            case .twice: { $0.rollback(); $0.rollback(); Library.read($0) }
            }
        }
    }

    private enum Act: String { case star, bin, add, edit, rename, deleteTag, merge, empty }

    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Cat", topics: [])
    private var box: ModelContainer!
    private var usual: (before: @MainActor (ModelContext) -> Void, undo: @MainActor (ModelContext) -> Void)!

    override func setUp() async throws {
        usual = (Library.before, Library.undo)
    }

    override func tearDown() async throws {
        Library.save = { try $0.save() }
        (Library.before, Library.undo) = usual
    }

    private func open(_ file: URL, allowsSave: Bool = true) throws -> ModelContainer {
        try ModelContainer(for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, allowsSave: allowsSave, cloudKitDatabase: .none))
    }

    private func start(readOnly: Bool) throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try autoreleasepool {
            let writable = try open(file)
            let library = Library(writable.mainContext)
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
            try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
        }
        box = try open(file, allowsSave: !readOnly)
    }

    /// Not buffered, so nothing is lost when the next line ends the process.
    private func say(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data("PROBE \(text)\n".utf8))
    }

    private func stored() throws -> Set<PersistentIdentifier> {
        let context = ModelContext(box)
        let quotes = try context.fetch(FetchDescriptor<Quote>()).map(\.persistentModelID)
        let tags = try context.fetch(FetchDescriptor<Tag>()).map(\.persistentModelID)
        return Set(quotes + tags)
    }

    /// Reads nothing of what was never stored, because that ends the process.
    private func describe(_ quotes: [Quote], _ stored: Set<PersistentIdentifier>) -> String {
        var parts: [String] = []
        for quote in quotes {
            guard stored.contains(quote.persistentModelID) else { parts.append("NEVER STORED"); continue }
            let star = quote.isFavorite ? "*" : "", bin = quote.dateDeleted == nil ? "" : "x"
            let tags = (quote.tags ?? []).map { stored.contains($0.persistentModelID) ? $0.name : "NEVER STORED" }
            parts.append("\(quote.text)\(star)\(bin){\(quote.author)}[\(tags.sorted().joined(separator: ","))]")
        }
        return parts.sorted().joined(separator: " ")
    }

    private func contents(of context: ModelContext, _ stored: Set<PersistentIdentifier>) throws -> String {
        let quotes = describe(try context.fetch(FetchDescriptor<Quote>()), stored)
        let tags = try context.fetch(FetchDescriptor<Tag>()).map { stored.contains($0.persistentModelID) ? $0.name : "NEVER STORED" }
        return "\(quotes) | \(tags.sorted().joined(separator: ","))"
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
        }
    }

    private func run(_ way: Way, _ act: Act, readOnly: Bool) throws {
        try start(readOnly: readOnly)
        let label = "\(readOnly ? "locked" : "full") \(way.rawValue) \(act.rawValue)"
        let main = box.mainContext, library = Library(main)
        let held = try main.fetch(FetchDescriptor<Quote>())
        var known = try stored()
        let onScreen = describe(held, known), before = try contents(of: main, known)

        (Library.before, Library.undo) = (way.before, way.undo)
        Library.save = { context in if readOnly { try context.save() } else { try context.saveOnFullDisk() } }
        do {
            try make(act, in: library)
            return say("\(label) NOTHING FAILED")
        } catch {}
        Library.save = { try $0.save() }

        // Nothing else may look at the context before this, because that could be what helps.
        let stillHeld = describe(held, known), shown = try contents(of: main, known), pending = main.hasChanges
        let isRight = stillHeld == onScreen && shown == before && !pending
        say("\(label) 1 \(isRight ? "ok" : "WRONG") held=\(stillHeld == onScreen) shown=\(shown == before) pending=\(pending) \(shown)")
        guard isRight, !readOnly else { return }

        try make(act, in: library)
        known = try stored()
        let after = try contents(of: main, known), kept = try contents(of: ModelContext(box), known)
        try make(act, in: library)
        known = try stored()
        let twice = try contents(of: main, known)
        try library.setFavorite(true, for: quote("Two", in: main))
        let end = try contents(of: main, known), keptEnd = try contents(of: ModelContext(box), known)
        let worked = after != before && kept == after && twice == after && keptEnd == end && end != after
        say("\(label) 2 \(worked ? "ok" : "WRONG") changed=\(after != before) kept=\(kept == after) same=\(twice == after) later=\(keptEnd == end) \(after)")
    }

    func test_full_plain_star() throws { try run(.plain, .star, readOnly: false) }
    func test_full_plain_bin() throws { try run(.plain, .bin, readOnly: false) }
    func test_full_plain_add() throws { try run(.plain, .add, readOnly: false) }
    func test_full_plain_edit() throws { try run(.plain, .edit, readOnly: false) }
    func test_full_plain_rename() throws { try run(.plain, .rename, readOnly: false) }
    func test_full_plain_deleteTag() throws { try run(.plain, .deleteTag, readOnly: false) }
    func test_full_plain_merge() throws { try run(.plain, .merge, readOnly: false) }
    func test_full_plain_empty() throws { try run(.plain, .empty, readOnly: false) }
    func test_full_read_star() throws { try run(.read, .star, readOnly: false) }
    func test_full_read_bin() throws { try run(.read, .bin, readOnly: false) }
    func test_full_read_add() throws { try run(.read, .add, readOnly: false) }
    func test_full_read_edit() throws { try run(.read, .edit, readOnly: false) }
    func test_full_read_rename() throws { try run(.read, .rename, readOnly: false) }
    func test_full_read_deleteTag() throws { try run(.read, .deleteTag, readOnly: false) }
    func test_full_read_merge() throws { try run(.read, .merge, readOnly: false) }
    func test_full_read_empty() throws { try run(.read, .empty, readOnly: false) }
    func test_full_readTwice_star() throws { try run(.readTwice, .star, readOnly: false) }
    func test_full_readTwice_bin() throws { try run(.readTwice, .bin, readOnly: false) }
    func test_full_readTwice_add() throws { try run(.readTwice, .add, readOnly: false) }
    func test_full_readTwice_edit() throws { try run(.readTwice, .edit, readOnly: false) }
    func test_full_readTwice_rename() throws { try run(.readTwice, .rename, readOnly: false) }
    func test_full_readTwice_deleteTag() throws { try run(.readTwice, .deleteTag, readOnly: false) }
    func test_full_readTwice_merge() throws { try run(.readTwice, .merge, readOnly: false) }
    func test_full_readTwice_empty() throws { try run(.readTwice, .empty, readOnly: false) }
    func test_full_look_star() throws { try run(.look, .star, readOnly: false) }
    func test_full_look_bin() throws { try run(.look, .bin, readOnly: false) }
    func test_full_look_add() throws { try run(.look, .add, readOnly: false) }
    func test_full_look_edit() throws { try run(.look, .edit, readOnly: false) }
    func test_full_look_rename() throws { try run(.look, .rename, readOnly: false) }
    func test_full_look_deleteTag() throws { try run(.look, .deleteTag, readOnly: false) }
    func test_full_look_merge() throws { try run(.look, .merge, readOnly: false) }
    func test_full_look_empty() throws { try run(.look, .empty, readOnly: false) }
    func test_full_lookRead_star() throws { try run(.lookRead, .star, readOnly: false) }
    func test_full_lookRead_bin() throws { try run(.lookRead, .bin, readOnly: false) }
    func test_full_lookRead_add() throws { try run(.lookRead, .add, readOnly: false) }
    func test_full_lookRead_edit() throws { try run(.lookRead, .edit, readOnly: false) }
    func test_full_lookRead_rename() throws { try run(.lookRead, .rename, readOnly: false) }
    func test_full_lookRead_deleteTag() throws { try run(.lookRead, .deleteTag, readOnly: false) }
    func test_full_lookRead_merge() throws { try run(.lookRead, .merge, readOnly: false) }
    func test_full_lookRead_empty() throws { try run(.lookRead, .empty, readOnly: false) }
    func test_full_hasRead_star() throws { try run(.hasRead, .star, readOnly: false) }
    func test_full_hasRead_bin() throws { try run(.hasRead, .bin, readOnly: false) }
    func test_full_hasRead_add() throws { try run(.hasRead, .add, readOnly: false) }
    func test_full_hasRead_edit() throws { try run(.hasRead, .edit, readOnly: false) }
    func test_full_hasRead_rename() throws { try run(.hasRead, .rename, readOnly: false) }
    func test_full_hasRead_deleteTag() throws { try run(.hasRead, .deleteTag, readOnly: false) }
    func test_full_hasRead_merge() throws { try run(.hasRead, .merge, readOnly: false) }
    func test_full_hasRead_empty() throws { try run(.hasRead, .empty, readOnly: false) }
    func test_full_process_star() throws { try run(.process, .star, readOnly: false) }
    func test_full_process_bin() throws { try run(.process, .bin, readOnly: false) }
    func test_full_process_add() throws { try run(.process, .add, readOnly: false) }
    func test_full_process_edit() throws { try run(.process, .edit, readOnly: false) }
    func test_full_process_rename() throws { try run(.process, .rename, readOnly: false) }
    func test_full_process_deleteTag() throws { try run(.process, .deleteTag, readOnly: false) }
    func test_full_process_merge() throws { try run(.process, .merge, readOnly: false) }
    func test_full_process_empty() throws { try run(.process, .empty, readOnly: false) }
    func test_full_processRead_star() throws { try run(.processRead, .star, readOnly: false) }
    func test_full_processRead_bin() throws { try run(.processRead, .bin, readOnly: false) }
    func test_full_processRead_add() throws { try run(.processRead, .add, readOnly: false) }
    func test_full_processRead_edit() throws { try run(.processRead, .edit, readOnly: false) }
    func test_full_processRead_rename() throws { try run(.processRead, .rename, readOnly: false) }
    func test_full_processRead_deleteTag() throws { try run(.processRead, .deleteTag, readOnly: false) }
    func test_full_processRead_merge() throws { try run(.processRead, .merge, readOnly: false) }
    func test_full_processRead_empty() throws { try run(.processRead, .empty, readOnly: false) }
    func test_full_lookFirst_star() throws { try run(.lookFirst, .star, readOnly: false) }
    func test_full_lookFirst_bin() throws { try run(.lookFirst, .bin, readOnly: false) }
    func test_full_lookFirst_add() throws { try run(.lookFirst, .add, readOnly: false) }
    func test_full_lookFirst_edit() throws { try run(.lookFirst, .edit, readOnly: false) }
    func test_full_lookFirst_rename() throws { try run(.lookFirst, .rename, readOnly: false) }
    func test_full_lookFirst_deleteTag() throws { try run(.lookFirst, .deleteTag, readOnly: false) }
    func test_full_lookFirst_merge() throws { try run(.lookFirst, .merge, readOnly: false) }
    func test_full_lookFirst_empty() throws { try run(.lookFirst, .empty, readOnly: false) }
    func test_full_lookFirstRead_star() throws { try run(.lookFirstRead, .star, readOnly: false) }
    func test_full_lookFirstRead_bin() throws { try run(.lookFirstRead, .bin, readOnly: false) }
    func test_full_lookFirstRead_add() throws { try run(.lookFirstRead, .add, readOnly: false) }
    func test_full_lookFirstRead_edit() throws { try run(.lookFirstRead, .edit, readOnly: false) }
    func test_full_lookFirstRead_rename() throws { try run(.lookFirstRead, .rename, readOnly: false) }
    func test_full_lookFirstRead_deleteTag() throws { try run(.lookFirstRead, .deleteTag, readOnly: false) }
    func test_full_lookFirstRead_merge() throws { try run(.lookFirstRead, .merge, readOnly: false) }
    func test_full_lookFirstRead_empty() throws { try run(.lookFirstRead, .empty, readOnly: false) }
    func test_full_processFirstRead_star() throws { try run(.processFirstRead, .star, readOnly: false) }
    func test_full_processFirstRead_bin() throws { try run(.processFirstRead, .bin, readOnly: false) }
    func test_full_processFirstRead_add() throws { try run(.processFirstRead, .add, readOnly: false) }
    func test_full_processFirstRead_edit() throws { try run(.processFirstRead, .edit, readOnly: false) }
    func test_full_processFirstRead_rename() throws { try run(.processFirstRead, .rename, readOnly: false) }
    func test_full_processFirstRead_deleteTag() throws { try run(.processFirstRead, .deleteTag, readOnly: false) }
    func test_full_processFirstRead_merge() throws { try run(.processFirstRead, .merge, readOnly: false) }
    func test_full_processFirstRead_empty() throws { try run(.processFirstRead, .empty, readOnly: false) }
    func test_full_lookAfter_star() throws { try run(.lookAfter, .star, readOnly: false) }
    func test_full_lookAfter_bin() throws { try run(.lookAfter, .bin, readOnly: false) }
    func test_full_lookAfter_add() throws { try run(.lookAfter, .add, readOnly: false) }
    func test_full_lookAfter_edit() throws { try run(.lookAfter, .edit, readOnly: false) }
    func test_full_lookAfter_rename() throws { try run(.lookAfter, .rename, readOnly: false) }
    func test_full_lookAfter_deleteTag() throws { try run(.lookAfter, .deleteTag, readOnly: false) }
    func test_full_lookAfter_merge() throws { try run(.lookAfter, .merge, readOnly: false) }
    func test_full_lookAfter_empty() throws { try run(.lookAfter, .empty, readOnly: false) }
    func test_full_twice_star() throws { try run(.twice, .star, readOnly: false) }
    func test_full_twice_bin() throws { try run(.twice, .bin, readOnly: false) }
    func test_full_twice_add() throws { try run(.twice, .add, readOnly: false) }
    func test_full_twice_edit() throws { try run(.twice, .edit, readOnly: false) }
    func test_full_twice_rename() throws { try run(.twice, .rename, readOnly: false) }
    func test_full_twice_deleteTag() throws { try run(.twice, .deleteTag, readOnly: false) }
    func test_full_twice_merge() throws { try run(.twice, .merge, readOnly: false) }
    func test_full_twice_empty() throws { try run(.twice, .empty, readOnly: false) }
    func test_full_all_star() throws { try run(.all, .star, readOnly: false) }
    func test_full_all_bin() throws { try run(.all, .bin, readOnly: false) }
    func test_full_all_add() throws { try run(.all, .add, readOnly: false) }
    func test_full_all_edit() throws { try run(.all, .edit, readOnly: false) }
    func test_full_all_rename() throws { try run(.all, .rename, readOnly: false) }
    func test_full_all_deleteTag() throws { try run(.all, .deleteTag, readOnly: false) }
    func test_full_all_merge() throws { try run(.all, .merge, readOnly: false) }
    func test_full_all_empty() throws { try run(.all, .empty, readOnly: false) }
    func test_locked_plain_star() throws { try run(.plain, .star, readOnly: true) }
    func test_locked_plain_bin() throws { try run(.plain, .bin, readOnly: true) }
    func test_locked_plain_add() throws { try run(.plain, .add, readOnly: true) }
    func test_locked_plain_edit() throws { try run(.plain, .edit, readOnly: true) }
    func test_locked_plain_rename() throws { try run(.plain, .rename, readOnly: true) }
    func test_locked_plain_deleteTag() throws { try run(.plain, .deleteTag, readOnly: true) }
    func test_locked_plain_merge() throws { try run(.plain, .merge, readOnly: true) }
    func test_locked_plain_empty() throws { try run(.plain, .empty, readOnly: true) }
    func test_locked_read_star() throws { try run(.read, .star, readOnly: true) }
    func test_locked_read_bin() throws { try run(.read, .bin, readOnly: true) }
    func test_locked_read_add() throws { try run(.read, .add, readOnly: true) }
    func test_locked_read_edit() throws { try run(.read, .edit, readOnly: true) }
    func test_locked_read_rename() throws { try run(.read, .rename, readOnly: true) }
    func test_locked_read_deleteTag() throws { try run(.read, .deleteTag, readOnly: true) }
    func test_locked_read_merge() throws { try run(.read, .merge, readOnly: true) }
    func test_locked_read_empty() throws { try run(.read, .empty, readOnly: true) }
    func test_locked_readTwice_star() throws { try run(.readTwice, .star, readOnly: true) }
    func test_locked_readTwice_bin() throws { try run(.readTwice, .bin, readOnly: true) }
    func test_locked_readTwice_add() throws { try run(.readTwice, .add, readOnly: true) }
    func test_locked_readTwice_edit() throws { try run(.readTwice, .edit, readOnly: true) }
    func test_locked_readTwice_rename() throws { try run(.readTwice, .rename, readOnly: true) }
    func test_locked_readTwice_deleteTag() throws { try run(.readTwice, .deleteTag, readOnly: true) }
    func test_locked_readTwice_merge() throws { try run(.readTwice, .merge, readOnly: true) }
    func test_locked_readTwice_empty() throws { try run(.readTwice, .empty, readOnly: true) }
    func test_locked_look_star() throws { try run(.look, .star, readOnly: true) }
    func test_locked_look_bin() throws { try run(.look, .bin, readOnly: true) }
    func test_locked_look_add() throws { try run(.look, .add, readOnly: true) }
    func test_locked_look_edit() throws { try run(.look, .edit, readOnly: true) }
    func test_locked_look_rename() throws { try run(.look, .rename, readOnly: true) }
    func test_locked_look_deleteTag() throws { try run(.look, .deleteTag, readOnly: true) }
    func test_locked_look_merge() throws { try run(.look, .merge, readOnly: true) }
    func test_locked_look_empty() throws { try run(.look, .empty, readOnly: true) }
    func test_locked_lookRead_star() throws { try run(.lookRead, .star, readOnly: true) }
    func test_locked_lookRead_bin() throws { try run(.lookRead, .bin, readOnly: true) }
    func test_locked_lookRead_add() throws { try run(.lookRead, .add, readOnly: true) }
    func test_locked_lookRead_edit() throws { try run(.lookRead, .edit, readOnly: true) }
    func test_locked_lookRead_rename() throws { try run(.lookRead, .rename, readOnly: true) }
    func test_locked_lookRead_deleteTag() throws { try run(.lookRead, .deleteTag, readOnly: true) }
    func test_locked_lookRead_merge() throws { try run(.lookRead, .merge, readOnly: true) }
    func test_locked_lookRead_empty() throws { try run(.lookRead, .empty, readOnly: true) }
    func test_locked_hasRead_star() throws { try run(.hasRead, .star, readOnly: true) }
    func test_locked_hasRead_bin() throws { try run(.hasRead, .bin, readOnly: true) }
    func test_locked_hasRead_add() throws { try run(.hasRead, .add, readOnly: true) }
    func test_locked_hasRead_edit() throws { try run(.hasRead, .edit, readOnly: true) }
    func test_locked_hasRead_rename() throws { try run(.hasRead, .rename, readOnly: true) }
    func test_locked_hasRead_deleteTag() throws { try run(.hasRead, .deleteTag, readOnly: true) }
    func test_locked_hasRead_merge() throws { try run(.hasRead, .merge, readOnly: true) }
    func test_locked_hasRead_empty() throws { try run(.hasRead, .empty, readOnly: true) }
    func test_locked_process_star() throws { try run(.process, .star, readOnly: true) }
    func test_locked_process_bin() throws { try run(.process, .bin, readOnly: true) }
    func test_locked_process_add() throws { try run(.process, .add, readOnly: true) }
    func test_locked_process_edit() throws { try run(.process, .edit, readOnly: true) }
    func test_locked_process_rename() throws { try run(.process, .rename, readOnly: true) }
    func test_locked_process_deleteTag() throws { try run(.process, .deleteTag, readOnly: true) }
    func test_locked_process_merge() throws { try run(.process, .merge, readOnly: true) }
    func test_locked_process_empty() throws { try run(.process, .empty, readOnly: true) }
    func test_locked_processRead_star() throws { try run(.processRead, .star, readOnly: true) }
    func test_locked_processRead_bin() throws { try run(.processRead, .bin, readOnly: true) }
    func test_locked_processRead_add() throws { try run(.processRead, .add, readOnly: true) }
    func test_locked_processRead_edit() throws { try run(.processRead, .edit, readOnly: true) }
    func test_locked_processRead_rename() throws { try run(.processRead, .rename, readOnly: true) }
    func test_locked_processRead_deleteTag() throws { try run(.processRead, .deleteTag, readOnly: true) }
    func test_locked_processRead_merge() throws { try run(.processRead, .merge, readOnly: true) }
    func test_locked_processRead_empty() throws { try run(.processRead, .empty, readOnly: true) }
    func test_locked_lookFirst_star() throws { try run(.lookFirst, .star, readOnly: true) }
    func test_locked_lookFirst_bin() throws { try run(.lookFirst, .bin, readOnly: true) }
    func test_locked_lookFirst_add() throws { try run(.lookFirst, .add, readOnly: true) }
    func test_locked_lookFirst_edit() throws { try run(.lookFirst, .edit, readOnly: true) }
    func test_locked_lookFirst_rename() throws { try run(.lookFirst, .rename, readOnly: true) }
    func test_locked_lookFirst_deleteTag() throws { try run(.lookFirst, .deleteTag, readOnly: true) }
    func test_locked_lookFirst_merge() throws { try run(.lookFirst, .merge, readOnly: true) }
    func test_locked_lookFirst_empty() throws { try run(.lookFirst, .empty, readOnly: true) }
    func test_locked_lookFirstRead_star() throws { try run(.lookFirstRead, .star, readOnly: true) }
    func test_locked_lookFirstRead_bin() throws { try run(.lookFirstRead, .bin, readOnly: true) }
    func test_locked_lookFirstRead_add() throws { try run(.lookFirstRead, .add, readOnly: true) }
    func test_locked_lookFirstRead_edit() throws { try run(.lookFirstRead, .edit, readOnly: true) }
    func test_locked_lookFirstRead_rename() throws { try run(.lookFirstRead, .rename, readOnly: true) }
    func test_locked_lookFirstRead_deleteTag() throws { try run(.lookFirstRead, .deleteTag, readOnly: true) }
    func test_locked_lookFirstRead_merge() throws { try run(.lookFirstRead, .merge, readOnly: true) }
    func test_locked_lookFirstRead_empty() throws { try run(.lookFirstRead, .empty, readOnly: true) }
    func test_locked_processFirstRead_star() throws { try run(.processFirstRead, .star, readOnly: true) }
    func test_locked_processFirstRead_bin() throws { try run(.processFirstRead, .bin, readOnly: true) }
    func test_locked_processFirstRead_add() throws { try run(.processFirstRead, .add, readOnly: true) }
    func test_locked_processFirstRead_edit() throws { try run(.processFirstRead, .edit, readOnly: true) }
    func test_locked_processFirstRead_rename() throws { try run(.processFirstRead, .rename, readOnly: true) }
    func test_locked_processFirstRead_deleteTag() throws { try run(.processFirstRead, .deleteTag, readOnly: true) }
    func test_locked_processFirstRead_merge() throws { try run(.processFirstRead, .merge, readOnly: true) }
    func test_locked_processFirstRead_empty() throws { try run(.processFirstRead, .empty, readOnly: true) }
    func test_locked_lookAfter_star() throws { try run(.lookAfter, .star, readOnly: true) }
    func test_locked_lookAfter_bin() throws { try run(.lookAfter, .bin, readOnly: true) }
    func test_locked_lookAfter_add() throws { try run(.lookAfter, .add, readOnly: true) }
    func test_locked_lookAfter_edit() throws { try run(.lookAfter, .edit, readOnly: true) }
    func test_locked_lookAfter_rename() throws { try run(.lookAfter, .rename, readOnly: true) }
    func test_locked_lookAfter_deleteTag() throws { try run(.lookAfter, .deleteTag, readOnly: true) }
    func test_locked_lookAfter_merge() throws { try run(.lookAfter, .merge, readOnly: true) }
    func test_locked_lookAfter_empty() throws { try run(.lookAfter, .empty, readOnly: true) }
    func test_locked_twice_star() throws { try run(.twice, .star, readOnly: true) }
    func test_locked_twice_bin() throws { try run(.twice, .bin, readOnly: true) }
    func test_locked_twice_add() throws { try run(.twice, .add, readOnly: true) }
    func test_locked_twice_edit() throws { try run(.twice, .edit, readOnly: true) }
    func test_locked_twice_rename() throws { try run(.twice, .rename, readOnly: true) }
    func test_locked_twice_deleteTag() throws { try run(.twice, .deleteTag, readOnly: true) }
    func test_locked_twice_merge() throws { try run(.twice, .merge, readOnly: true) }
    func test_locked_twice_empty() throws { try run(.twice, .empty, readOnly: true) }
    func test_locked_all_star() throws { try run(.all, .star, readOnly: true) }
    func test_locked_all_bin() throws { try run(.all, .bin, readOnly: true) }
    func test_locked_all_add() throws { try run(.all, .add, readOnly: true) }
    func test_locked_all_edit() throws { try run(.all, .edit, readOnly: true) }
    func test_locked_all_rename() throws { try run(.all, .rename, readOnly: true) }
    func test_locked_all_deleteTag() throws { try run(.all, .deleteTag, readOnly: true) }
    func test_locked_all_merge() throws { try run(.all, .merge, readOnly: true) }
    func test_locked_all_empty() throws { try run(.all, .empty, readOnly: true) }
}
