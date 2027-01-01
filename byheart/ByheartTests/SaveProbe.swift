import ByheartCore
import Darwin
import Foundation
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. What does a disk that is really full do, and does the way back work there too?
@MainActor
final class SaveProbe: XCTestCase {
    /// Real and reopened fill up a small disk. Soft is what the other tests use, strict lets nothing be written at all.
    private enum Mode: String {
        case real, reopened, soft, strict
        var usesDisk: Bool { self == .real || self == .reopened }
    }

    private enum Way: String {
        case plain, read, readTwice, warm

        @MainActor var undo: @MainActor (ModelContext) -> Void {
            switch self {
            case .plain: { $0.rollback() }
            case .read: { $0.rollback(); SaveProbe.read($0) }
            case .readTwice, .warm: { $0.rollback(); SaveProbe.read($0); SaveProbe.read($0) }
            }
        }
    }

    private enum Act: String { case star, bin, add, edit, rename, deleteTag, merge, empty }

    private static let disk = URL(filePath: "/private/tmp/full")
    private static let filler = disk.appending(path: "filler")

    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Cat", topics: [])
    private var box: ModelContainer!
    private var usual: (@MainActor (ModelContext) -> Void)!

    override func setUp() async throws {
        usual = Library.undo
    }

    override func tearDown() async throws {
        Library.save = { try $0.save() }
        Library.undo = usual
        try? FileManager.default.removeItem(at: Self.filler)
    }

    private static func read(_ context: ModelContext) {
        _ = try? context.fetch(FetchDescriptor<Quote>())
        _ = try? context.fetch(FetchDescriptor<Tag>())
    }

    /// Has every tag of every quote in memory before the change, so that nothing is left to read afterwards.
    private static func warm(_ context: ModelContext) {
        for quote in (try? context.fetch(FetchDescriptor<Quote>())) ?? [] { _ = quote.tags?.map(\.name) }
        for tag in (try? context.fetch(FetchDescriptor<Tag>())) ?? [] { _ = tag.quotes?.map(\.text) }
    }

    private static func saveStrictly(_ context: ModelContext) throws {
        signal(SIGXFSZ, SIG_IGN)
        var usual = rlimit()
        getrlimit(RLIMIT_FSIZE, &usual)
        var none = rlimit(rlim_cur: 0, rlim_max: usual.rlim_max)
        setrlimit(RLIMIT_FSIZE, &none)
        defer { setrlimit(RLIMIT_FSIZE, &usual) }
        try context.save()
    }

    private func open(_ file: URL) throws -> ModelContainer {
        try ModelContainer(for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    }

    private func start(_ mode: Mode) throws {
        var folder = URL.temporaryDirectory
        if mode.usesDisk {
            folder = Self.disk
            guard let old = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { throw XCTSkip("No small disk") }
            for file in old where !file.lastPathComponent.hasPrefix(".") { try? FileManager.default.removeItem(at: file) }
        }
        let file = folder.appending(path: "\(UUID()).store")
        try autoreleasepool {
            box = try open(file)
            let library = Library(box.mainContext)
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
            try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
            if mode == .reopened { box = nil }
        }
        if mode == .reopened { box = try open(file) }
    }

    /// Writes until not one more byte fits, also after everything has reached the disk.
    private func fill() -> String {
        let file = Darwin.open(Self.filler.path(percentEncoded: false), O_WRONLY | O_CREAT | O_APPEND, 0o600)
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
        return "filled \(total) in \(rounds) rounds, then \(reason)"
    }

    /// Not buffered, so nothing is lost when the next line ends the process.
    private func say(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data("PROBE \(text)\n".utf8))
    }

    private func name(_ error: any Error) -> String {
        let error = error as NSError
        let sqlite = error.userInfo["NSSQLiteErrorDomain"].map { " sqlite=\($0)" } ?? ""
        let under = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { " under=\($0.domain):\($0.code)" } ?? ""
        return "\(error.domain):\(error.code)\(sqlite)\(under) says=\(SaveFailure.text("Not saved.", error))"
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

    private func run(_ mode: Mode, _ way: Way, _ act: Act) throws {
        try start(mode)
        let label = "\(mode.rawValue) \(way.rawValue) \(act.rawValue)"
        let main = box.mainContext, library = Library(main)
        let held = try main.fetch(FetchDescriptor<Quote>())
        var known = try stored()
        let onScreen = describe(held, known), before = try contents(of: main, known)

        Library.undo = way.undo
        switch mode {
        case .real, .reopened: say("\(label) 0 \(fill())")
        case .soft: Library.save = { try $0.saveOnFullDisk() }
        case .strict: Library.save = { context in try MainActor.assumeIsolated { try SaveProbe.saveStrictly(context) } }
        }
        // Twice, because someone may try again while the disk is still full. It also stays full for the readings.
        for step in 1...2 {
            if way == .warm { Self.warm(main) }
            do {
                try make(act, in: library)
                return say("\(label) \(step) NOTHING FAILED")
            } catch {
                say("\(label) 0 \(name(error))")
            }
            let stillHeld = describe(held, known), shown = try contents(of: main, known), pending = main.hasChanges
            let isRight = stillHeld == onScreen && shown == before && !pending
            say("\(label) \(step) \(isRight ? "ok" : "WRONG") held=\(stillHeld == onScreen) shown=\(shown == before) pending=\(pending) \(shown)")
            guard isRight else { return }
        }
        Library.save = { try $0.save() }
        try? FileManager.default.removeItem(at: Self.filler)

        try make(act, in: library)
        known = try stored()
        let after = try contents(of: main, known), kept = try contents(of: ModelContext(box), known)
        try make(act, in: library)
        known = try stored()
        let twice = try contents(of: main, known)
        try library.setFavorite(true, for: quote("Two", in: main))
        let end = try contents(of: main, known), keptEnd = try contents(of: ModelContext(box), known)
        let worked = after != before && kept == after && twice == after && keptEnd == end && end != after
        say("\(label) 3 \(worked ? "ok" : "WRONG") changed=\(after != before) kept=\(kept == after) same=\(twice == after) later=\(keptEnd == end) \(after)")
    }

    func test_real_plain_star() throws { try run(.real, .plain, .star) }
    func test_real_plain_bin() throws { try run(.real, .plain, .bin) }
    func test_real_plain_add() throws { try run(.real, .plain, .add) }
    func test_real_plain_edit() throws { try run(.real, .plain, .edit) }
    func test_real_plain_rename() throws { try run(.real, .plain, .rename) }
    func test_real_plain_deleteTag() throws { try run(.real, .plain, .deleteTag) }
    func test_real_plain_merge() throws { try run(.real, .plain, .merge) }
    func test_real_plain_empty() throws { try run(.real, .plain, .empty) }
    func test_real_read_star() throws { try run(.real, .read, .star) }
    func test_real_read_bin() throws { try run(.real, .read, .bin) }
    func test_real_read_add() throws { try run(.real, .read, .add) }
    func test_real_read_edit() throws { try run(.real, .read, .edit) }
    func test_real_read_rename() throws { try run(.real, .read, .rename) }
    func test_real_read_deleteTag() throws { try run(.real, .read, .deleteTag) }
    func test_real_read_merge() throws { try run(.real, .read, .merge) }
    func test_real_read_empty() throws { try run(.real, .read, .empty) }
    func test_real_readTwice_star() throws { try run(.real, .readTwice, .star) }
    func test_real_readTwice_bin() throws { try run(.real, .readTwice, .bin) }
    func test_real_readTwice_add() throws { try run(.real, .readTwice, .add) }
    func test_real_readTwice_edit() throws { try run(.real, .readTwice, .edit) }
    func test_real_readTwice_rename() throws { try run(.real, .readTwice, .rename) }
    func test_real_readTwice_deleteTag() throws { try run(.real, .readTwice, .deleteTag) }
    func test_real_readTwice_merge() throws { try run(.real, .readTwice, .merge) }
    func test_real_readTwice_empty() throws { try run(.real, .readTwice, .empty) }
    func test_real_warm_star() throws { try run(.real, .warm, .star) }
    func test_real_warm_bin() throws { try run(.real, .warm, .bin) }
    func test_real_warm_add() throws { try run(.real, .warm, .add) }
    func test_real_warm_edit() throws { try run(.real, .warm, .edit) }
    func test_real_warm_rename() throws { try run(.real, .warm, .rename) }
    func test_real_warm_deleteTag() throws { try run(.real, .warm, .deleteTag) }
    func test_real_warm_merge() throws { try run(.real, .warm, .merge) }
    func test_real_warm_empty() throws { try run(.real, .warm, .empty) }
    func test_reopened_plain_star() throws { try run(.reopened, .plain, .star) }
    func test_reopened_plain_bin() throws { try run(.reopened, .plain, .bin) }
    func test_reopened_plain_add() throws { try run(.reopened, .plain, .add) }
    func test_reopened_plain_edit() throws { try run(.reopened, .plain, .edit) }
    func test_reopened_plain_rename() throws { try run(.reopened, .plain, .rename) }
    func test_reopened_plain_deleteTag() throws { try run(.reopened, .plain, .deleteTag) }
    func test_reopened_plain_merge() throws { try run(.reopened, .plain, .merge) }
    func test_reopened_plain_empty() throws { try run(.reopened, .plain, .empty) }
    func test_reopened_read_star() throws { try run(.reopened, .read, .star) }
    func test_reopened_read_bin() throws { try run(.reopened, .read, .bin) }
    func test_reopened_read_add() throws { try run(.reopened, .read, .add) }
    func test_reopened_read_edit() throws { try run(.reopened, .read, .edit) }
    func test_reopened_read_rename() throws { try run(.reopened, .read, .rename) }
    func test_reopened_read_deleteTag() throws { try run(.reopened, .read, .deleteTag) }
    func test_reopened_read_merge() throws { try run(.reopened, .read, .merge) }
    func test_reopened_read_empty() throws { try run(.reopened, .read, .empty) }
    func test_reopened_readTwice_star() throws { try run(.reopened, .readTwice, .star) }
    func test_reopened_readTwice_bin() throws { try run(.reopened, .readTwice, .bin) }
    func test_reopened_readTwice_add() throws { try run(.reopened, .readTwice, .add) }
    func test_reopened_readTwice_edit() throws { try run(.reopened, .readTwice, .edit) }
    func test_reopened_readTwice_rename() throws { try run(.reopened, .readTwice, .rename) }
    func test_reopened_readTwice_deleteTag() throws { try run(.reopened, .readTwice, .deleteTag) }
    func test_reopened_readTwice_merge() throws { try run(.reopened, .readTwice, .merge) }
    func test_reopened_readTwice_empty() throws { try run(.reopened, .readTwice, .empty) }
    func test_reopened_warm_star() throws { try run(.reopened, .warm, .star) }
    func test_reopened_warm_bin() throws { try run(.reopened, .warm, .bin) }
    func test_reopened_warm_add() throws { try run(.reopened, .warm, .add) }
    func test_reopened_warm_edit() throws { try run(.reopened, .warm, .edit) }
    func test_reopened_warm_rename() throws { try run(.reopened, .warm, .rename) }
    func test_reopened_warm_deleteTag() throws { try run(.reopened, .warm, .deleteTag) }
    func test_reopened_warm_merge() throws { try run(.reopened, .warm, .merge) }
    func test_reopened_warm_empty() throws { try run(.reopened, .warm, .empty) }
    func test_soft_plain_star() throws { try run(.soft, .plain, .star) }
    func test_soft_plain_bin() throws { try run(.soft, .plain, .bin) }
    func test_soft_plain_add() throws { try run(.soft, .plain, .add) }
    func test_soft_plain_edit() throws { try run(.soft, .plain, .edit) }
    func test_soft_plain_rename() throws { try run(.soft, .plain, .rename) }
    func test_soft_plain_deleteTag() throws { try run(.soft, .plain, .deleteTag) }
    func test_soft_plain_merge() throws { try run(.soft, .plain, .merge) }
    func test_soft_plain_empty() throws { try run(.soft, .plain, .empty) }
    func test_soft_read_star() throws { try run(.soft, .read, .star) }
    func test_soft_read_bin() throws { try run(.soft, .read, .bin) }
    func test_soft_read_add() throws { try run(.soft, .read, .add) }
    func test_soft_read_edit() throws { try run(.soft, .read, .edit) }
    func test_soft_read_rename() throws { try run(.soft, .read, .rename) }
    func test_soft_read_deleteTag() throws { try run(.soft, .read, .deleteTag) }
    func test_soft_read_merge() throws { try run(.soft, .read, .merge) }
    func test_soft_read_empty() throws { try run(.soft, .read, .empty) }
    func test_soft_readTwice_star() throws { try run(.soft, .readTwice, .star) }
    func test_soft_readTwice_bin() throws { try run(.soft, .readTwice, .bin) }
    func test_soft_readTwice_add() throws { try run(.soft, .readTwice, .add) }
    func test_soft_readTwice_edit() throws { try run(.soft, .readTwice, .edit) }
    func test_soft_readTwice_rename() throws { try run(.soft, .readTwice, .rename) }
    func test_soft_readTwice_deleteTag() throws { try run(.soft, .readTwice, .deleteTag) }
    func test_soft_readTwice_merge() throws { try run(.soft, .readTwice, .merge) }
    func test_soft_readTwice_empty() throws { try run(.soft, .readTwice, .empty) }
    func test_soft_warm_star() throws { try run(.soft, .warm, .star) }
    func test_soft_warm_bin() throws { try run(.soft, .warm, .bin) }
    func test_soft_warm_add() throws { try run(.soft, .warm, .add) }
    func test_soft_warm_edit() throws { try run(.soft, .warm, .edit) }
    func test_soft_warm_rename() throws { try run(.soft, .warm, .rename) }
    func test_soft_warm_deleteTag() throws { try run(.soft, .warm, .deleteTag) }
    func test_soft_warm_merge() throws { try run(.soft, .warm, .merge) }
    func test_soft_warm_empty() throws { try run(.soft, .warm, .empty) }
    func test_strict_readTwice_star() throws { try run(.strict, .readTwice, .star) }
    func test_strict_readTwice_bin() throws { try run(.strict, .readTwice, .bin) }
    func test_strict_readTwice_add() throws { try run(.strict, .readTwice, .add) }
    func test_strict_readTwice_edit() throws { try run(.strict, .readTwice, .edit) }
    func test_strict_readTwice_rename() throws { try run(.strict, .readTwice, .rename) }
    func test_strict_readTwice_deleteTag() throws { try run(.strict, .readTwice, .deleteTag) }
    func test_strict_readTwice_merge() throws { try run(.strict, .readTwice, .merge) }
    func test_strict_readTwice_empty() throws { try run(.strict, .readTwice, .empty) }
    func test_strict_warm_star() throws { try run(.strict, .warm, .star) }
    func test_strict_warm_bin() throws { try run(.strict, .warm, .bin) }
    func test_strict_warm_add() throws { try run(.strict, .warm, .add) }
    func test_strict_warm_edit() throws { try run(.strict, .warm, .edit) }
    func test_strict_warm_rename() throws { try run(.strict, .warm, .rename) }
    func test_strict_warm_deleteTag() throws { try run(.strict, .warm, .deleteTag) }
    func test_strict_warm_merge() throws { try run(.strict, .warm, .merge) }
    func test_strict_warm_empty() throws { try run(.strict, .warm, .empty) }
}
