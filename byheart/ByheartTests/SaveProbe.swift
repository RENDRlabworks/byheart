import ByheartCore
import Darwin
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. Which way back works after a save that really failed?
@MainActor
final class SaveProbe: XCTestCase {
    private enum Way: String {
        /// Roll back, then read everything again.
        case refetch
        /// Tell the context once more what it was saving, so that rolling back has something to undo.
        case remind
        /// The same, but with new objects deleted in place of inserted.
        case remove
        /// Copy what is stored onto the objects by hand, and roll back after that.
        case copyFirst
        /// Roll back, and copy by hand after that.
        case copyAfter
        /// Go on with a new context.
        case fresh
        /// Find out before the save is tried.
        case ask
    }

    private enum Act: String { case star, bin, add, edit, rename, deleteTag, merge, empty }

    private let schema = Schema([Quote.self, Tag.self])
    private let new = CatalogQuote(id: UUID(), text: "Four", author: "Cat", topics: [])
    private var box: ModelContainer!

    override func tearDown() async throws {
        Library.save = { try $0.save() }
    }

    private func open(_ url: URL, allowsSave: Bool = true) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, allowsSave: allowsSave, cloudKitDatabase: .none))
    }

    private func start(readOnly: Bool) throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try autoreleasepool {
            let writable = try open(url)
            let library = Library(writable.mainContext)
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", author: "Ann", tags: ["work"]))
            try library.delete(library.add(QuoteDraft(text: "Three", tags: ["work"])))
        }
        box = try open(url, allowsSave: !readOnly)
    }

    /// Not buffered, so nothing is lost when the next line ends the process.
    private func say(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data("PROBE \(text)\n".utf8))
    }

    private func describe(_ quotes: [Quote]) -> String {
        var parts: [String] = []
        for quote in quotes.sorted(by: { $0.text < $1.text }) {
            let star = quote.isFavorite ? "*" : "", bin = quote.dateDeleted == nil ? "" : "x"
            let tags = quote.sortedTags.map(\.name).joined(separator: ",")
            parts.append("\(quote.text)\(star)\(bin){\(quote.author)}[\(tags)]")
        }
        return parts.joined(separator: " ")
    }

    private func contents(of context: ModelContext) throws -> String {
        let quotes = describe(try context.fetch(FetchDescriptor<Quote>()))
        let tags = try context.fetch(FetchDescriptor<Tag>()).map(\.name).sorted().joined(separator: ",")
        return "\(quotes) | \(tags)"
    }

    private func state(_ context: ModelContext) -> String {
        "changes=\(context.hasChanges) ins=\(context.insertedModelsArray.count) upd=\(context.changedModelsArray.count) del=\(context.deletedModelsArray.count)"
    }

    /// Nothing can be written to a file while this runs, which is close to a full disk.
    private func full<Result>(_ work: () throws -> Result) rethrows -> Result {
        signal(SIGXFSZ, SIG_IGN)
        var old = rlimit()
        getrlimit(RLIMIT_FSIZE, &old)
        var none = rlimit(rlim_cur: 0, rlim_max: old.rlim_max)
        setrlimit(RLIMIT_FSIZE, &none)
        defer { setrlimit(RLIMIT_FSIZE, &old) }
        return try work()
    }

    private func stored() throws -> String { try contents(of: ModelContext(box)) }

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

    private func touch(_ models: [any PersistentModel]) {
        for model in models {
            if let quote = model as? Quote {
                let text = quote.text, tags = quote.tags
                quote.text = text
                quote.tags = tags
            } else if let tag = model as? Tag {
                let name = tag.name
                tag.name = name
            }
        }
    }

    private func copyStored(to context: ModelContext) throws {
        let stored = ModelContext(box)
        var tags: [UUID: Tag] = [:], quotes: [UUID: Quote] = [:]
        for tag in try context.fetch(FetchDescriptor<Tag>()) { tags[tag.uuid] = tag }
        for quote in try context.fetch(FetchDescriptor<Quote>()) { quotes[quote.uuid] = quote }
        for old in try stored.fetch(FetchDescriptor<Tag>()) {
            tags[old.uuid]?.name = old.name
            tags[old.uuid]?.colorHex = old.colorHex
        }
        for old in try stored.fetch(FetchDescriptor<Quote>()) {
            guard let quote = quotes[old.uuid] else { continue }
            quote.text = old.text
            quote.author = old.author
            quote.isFavorite = old.isFavorite
            quote.dateDeleted = old.dateDeleted
            quote.tags = (old.tags ?? []).compactMap { tags[$0.uuid] }
        }
    }

    private func run(_ way: Way, _ act: Act, readOnly: Bool) throws {
        let label = "\(readOnly ? "locked" : "full") \(way.rawValue) \(act.rawValue)"
        try start(readOnly: readOnly)
        let main = box.mainContext
        let before = try contents(of: main)
        let held = try main.fetch(FetchDescriptor<Quote>())
        var inserted: [any PersistentModel] = [], deleted: [any PersistentModel] = []
        Library.save = { [self] context in
            inserted = context.insertedModelsArray
            deleted = context.deletedModelsArray
            let changed = context.changedModelsArray
            let pending = state(context)
            if way == .ask { throw CocoaError(.fileWriteOutOfSpace) }
            var problem: (any Error)?
            do {
                if readOnly { try context.save() } else { try full { try context.save() } }
            } catch { problem = error }
            guard let problem else { return say("\(label) 0 THE SAVE WORKED") }
            say("\(label) 0 \((problem as NSError).domain) \((problem as NSError).code) before(\(pending)) after(\(state(context)))")
            switch way {
            case .remind:
                for model in inserted { context.insert(model) }
                touch(changed)
                for model in deleted { context.delete(model) }
            case .remove:
                for model in inserted { context.delete(model) }
                touch(changed)
                for model in deleted { context.delete(model) }
            case .copyFirst:
                for model in inserted { context.delete(model) }
                for model in deleted { context.delete(model) }
                try? copyStored(to: context)
            case .refetch, .copyAfter, .fresh, .ask: break
            }
            say("\(label) 0 way(\(state(context)))")
            throw problem
        }
        var library = Library(main)
        do {
            try make(act, in: library)
            return say("\(label) 0 NOTHING FAILED")
        } catch {}
        Library.save = { try $0.save() }
        if way == .copyAfter {
            for model in inserted { main.delete(model) }
            for model in deleted { main.insert(model) }
            try copyStored(to: main)
        }
        if way == .fresh { library = Library(ModelContext(box)) }
        let context = library.context
        _ = try context.fetch(FetchDescriptor<Quote>())
        _ = try context.fetch(FetchDescriptor<Tag>())
        say("\(label) 1 reading \(state(context))")
        let shown = try contents(of: context), kept = try stored()
        let verdict = shown == before ? "ok" : "WRONG"
        say("\(label) 1 \(verdict) store=\(kept == before) \(state(context)) \(shown)")
        if way != .fresh {
            let onScreen = describe(held)
            say("\(label) 1 held=\(before.hasPrefix(onScreen)) \(onScreen)")
        }
        guard !readOnly else { return say("\(label) DONE") }
        try make(act, in: library)
        let after = try contents(of: context), keptAfter = try stored()
        say("\(label) 2 changed=\(after != before) store=\(keptAfter == after) \(after)")
        if keptAfter != after { say("\(label) 2 STORED \(keptAfter)") }
        try make(act, in: library)
        let twice = try contents(of: context)
        say("\(label) 3 same=\(twice == after)")
        try library.setFavorite(true, for: quote("Two", in: context))
        let end = try contents(of: context), keptEnd = try stored()
        say("\(label) 4 store=\(keptEnd == end)")
        let seen = try contents(of: main)
        say("\(label) 5 main=\(seen == end) DONE")
    }

    /// Does the main context see what another context of the same store saves?
    func testAnotherContextSaves() async throws {
        try start(readOnly: false)
        let main = box.mainContext, one = try quote("One", in: main), two = try quote("Two", in: main)
        var seen = try contents(of: main)
        say("other start \(seen)")
        let other = ModelContext(box), library = Library(other)
        try library.setFavorite(true, for: quote("One", in: other))
        var value = one.isFavorite
        seen = try contents(of: main)
        say("other star at once: held=\(value) \(seen)")
        try await Task.sleep(for: .milliseconds(300))
        value = one.isFavorite
        seen = try contents(of: main)
        say("other star later: held=\(value) \(seen)")
        try library.add(QuoteDraft(text: "Four", tags: ["calm", "life"]))
        seen = try contents(of: main)
        say("other add: \(seen)")
        try library.update(quote("One", in: other), with: QuoteDraft(text: "One", author: "Dan", tags: ["calm"]))
        seen = try contents(of: main)
        say("other edit: \(seen)")
        let gone = try quote("Two", in: other)
        other.delete(gone)
        try other.save()
        say("other erase: has context=\(two.modelContext != nil)")
        seen = try contents(of: main)
        say("other erase: \(seen)")
        try await Task.sleep(for: .milliseconds(300))
        seen = try contents(of: main)
        say("other later: \(state(main)) \(seen)")
        try Library(main).setFavorite(false, for: one)
        seen = try stored()
        say("other then main saves: \(seen)")
    }

    /// Does a failed save in another context leave the main one alone?
    func testAnotherContextFails() throws {
        try start(readOnly: false)
        let main = box.mainContext
        let before = try contents(of: main)
        Library.save = { [self] context in try full { try context.save() } }
        for act in [Act.star, .add, .edit, .deleteTag, .merge, .empty] {
            do {
                try make(act, in: Library(ModelContext(box)))
                say("scratch \(act.rawValue) NOTHING FAILED")
            } catch {
                let seen = try contents(of: main)
                say("scratch \(act.rawValue) main ok=\(seen == before) \(state(main))")
            }
        }
        Library.save = { try $0.save() }
        try make(.add, in: Library(ModelContext(box)))
        let seen = try contents(of: main)
        say("scratch then add: \(seen)")
    }

    /// Does a context that is not the main one see what another process saves?
    func testAFreshContextSeesOthers() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        box = try open(url)
        let fresh = ModelContext(box)
        try Library(fresh).add(QuoteDraft(text: "One", tags: ["life"]))
        let outside = try open(url)
        try Library(outside.mainContext).add(QuoteDraft(text: "Two", tags: ["work"]))
        try Library(outside.mainContext).setFavorite(true, for: quote("One", in: outside.mainContext))
        let seen = try contents(of: fresh), seenByMain = try contents(of: box.mainContext)
        say("fresh sees \(seen)")
        say("main sees \(seenByMain)")
    }

    func test_full_refetch_star() throws { try run(.refetch, .star, readOnly: false) }
    func test_full_refetch_bin() throws { try run(.refetch, .bin, readOnly: false) }
    func test_full_refetch_add() throws { try run(.refetch, .add, readOnly: false) }
    func test_full_refetch_edit() throws { try run(.refetch, .edit, readOnly: false) }
    func test_full_refetch_rename() throws { try run(.refetch, .rename, readOnly: false) }
    func test_full_refetch_deleteTag() throws { try run(.refetch, .deleteTag, readOnly: false) }
    func test_full_refetch_merge() throws { try run(.refetch, .merge, readOnly: false) }
    func test_full_refetch_empty() throws { try run(.refetch, .empty, readOnly: false) }
    func test_full_remind_star() throws { try run(.remind, .star, readOnly: false) }
    func test_full_remind_bin() throws { try run(.remind, .bin, readOnly: false) }
    func test_full_remind_add() throws { try run(.remind, .add, readOnly: false) }
    func test_full_remind_edit() throws { try run(.remind, .edit, readOnly: false) }
    func test_full_remind_rename() throws { try run(.remind, .rename, readOnly: false) }
    func test_full_remind_deleteTag() throws { try run(.remind, .deleteTag, readOnly: false) }
    func test_full_remind_merge() throws { try run(.remind, .merge, readOnly: false) }
    func test_full_remind_empty() throws { try run(.remind, .empty, readOnly: false) }
    func test_full_remove_star() throws { try run(.remove, .star, readOnly: false) }
    func test_full_remove_bin() throws { try run(.remove, .bin, readOnly: false) }
    func test_full_remove_add() throws { try run(.remove, .add, readOnly: false) }
    func test_full_remove_edit() throws { try run(.remove, .edit, readOnly: false) }
    func test_full_remove_rename() throws { try run(.remove, .rename, readOnly: false) }
    func test_full_remove_deleteTag() throws { try run(.remove, .deleteTag, readOnly: false) }
    func test_full_remove_merge() throws { try run(.remove, .merge, readOnly: false) }
    func test_full_remove_empty() throws { try run(.remove, .empty, readOnly: false) }
    func test_full_copyFirst_star() throws { try run(.copyFirst, .star, readOnly: false) }
    func test_full_copyFirst_bin() throws { try run(.copyFirst, .bin, readOnly: false) }
    func test_full_copyFirst_add() throws { try run(.copyFirst, .add, readOnly: false) }
    func test_full_copyFirst_edit() throws { try run(.copyFirst, .edit, readOnly: false) }
    func test_full_copyFirst_rename() throws { try run(.copyFirst, .rename, readOnly: false) }
    func test_full_copyFirst_deleteTag() throws { try run(.copyFirst, .deleteTag, readOnly: false) }
    func test_full_copyFirst_merge() throws { try run(.copyFirst, .merge, readOnly: false) }
    func test_full_copyFirst_empty() throws { try run(.copyFirst, .empty, readOnly: false) }
    func test_full_copyAfter_star() throws { try run(.copyAfter, .star, readOnly: false) }
    func test_full_copyAfter_bin() throws { try run(.copyAfter, .bin, readOnly: false) }
    func test_full_copyAfter_add() throws { try run(.copyAfter, .add, readOnly: false) }
    func test_full_copyAfter_edit() throws { try run(.copyAfter, .edit, readOnly: false) }
    func test_full_copyAfter_rename() throws { try run(.copyAfter, .rename, readOnly: false) }
    func test_full_copyAfter_deleteTag() throws { try run(.copyAfter, .deleteTag, readOnly: false) }
    func test_full_copyAfter_merge() throws { try run(.copyAfter, .merge, readOnly: false) }
    func test_full_copyAfter_empty() throws { try run(.copyAfter, .empty, readOnly: false) }
    func test_full_fresh_star() throws { try run(.fresh, .star, readOnly: false) }
    func test_full_fresh_bin() throws { try run(.fresh, .bin, readOnly: false) }
    func test_full_fresh_add() throws { try run(.fresh, .add, readOnly: false) }
    func test_full_fresh_edit() throws { try run(.fresh, .edit, readOnly: false) }
    func test_full_fresh_rename() throws { try run(.fresh, .rename, readOnly: false) }
    func test_full_fresh_deleteTag() throws { try run(.fresh, .deleteTag, readOnly: false) }
    func test_full_fresh_merge() throws { try run(.fresh, .merge, readOnly: false) }
    func test_full_fresh_empty() throws { try run(.fresh, .empty, readOnly: false) }
    func test_full_ask_star() throws { try run(.ask, .star, readOnly: false) }
    func test_full_ask_bin() throws { try run(.ask, .bin, readOnly: false) }
    func test_full_ask_add() throws { try run(.ask, .add, readOnly: false) }
    func test_full_ask_edit() throws { try run(.ask, .edit, readOnly: false) }
    func test_full_ask_rename() throws { try run(.ask, .rename, readOnly: false) }
    func test_full_ask_deleteTag() throws { try run(.ask, .deleteTag, readOnly: false) }
    func test_full_ask_merge() throws { try run(.ask, .merge, readOnly: false) }
    func test_full_ask_empty() throws { try run(.ask, .empty, readOnly: false) }
    func test_locked_refetch_star() throws { try run(.refetch, .star, readOnly: true) }
    func test_locked_refetch_bin() throws { try run(.refetch, .bin, readOnly: true) }
    func test_locked_refetch_add() throws { try run(.refetch, .add, readOnly: true) }
    func test_locked_refetch_edit() throws { try run(.refetch, .edit, readOnly: true) }
    func test_locked_refetch_rename() throws { try run(.refetch, .rename, readOnly: true) }
    func test_locked_refetch_deleteTag() throws { try run(.refetch, .deleteTag, readOnly: true) }
    func test_locked_refetch_merge() throws { try run(.refetch, .merge, readOnly: true) }
    func test_locked_refetch_empty() throws { try run(.refetch, .empty, readOnly: true) }
    func test_locked_remind_star() throws { try run(.remind, .star, readOnly: true) }
    func test_locked_remind_bin() throws { try run(.remind, .bin, readOnly: true) }
    func test_locked_remind_add() throws { try run(.remind, .add, readOnly: true) }
    func test_locked_remind_edit() throws { try run(.remind, .edit, readOnly: true) }
    func test_locked_remind_rename() throws { try run(.remind, .rename, readOnly: true) }
    func test_locked_remind_deleteTag() throws { try run(.remind, .deleteTag, readOnly: true) }
    func test_locked_remind_merge() throws { try run(.remind, .merge, readOnly: true) }
    func test_locked_remind_empty() throws { try run(.remind, .empty, readOnly: true) }
    func test_locked_remove_star() throws { try run(.remove, .star, readOnly: true) }
    func test_locked_remove_bin() throws { try run(.remove, .bin, readOnly: true) }
    func test_locked_remove_add() throws { try run(.remove, .add, readOnly: true) }
    func test_locked_remove_edit() throws { try run(.remove, .edit, readOnly: true) }
    func test_locked_remove_rename() throws { try run(.remove, .rename, readOnly: true) }
    func test_locked_remove_deleteTag() throws { try run(.remove, .deleteTag, readOnly: true) }
    func test_locked_remove_merge() throws { try run(.remove, .merge, readOnly: true) }
    func test_locked_remove_empty() throws { try run(.remove, .empty, readOnly: true) }
    func test_locked_copyFirst_star() throws { try run(.copyFirst, .star, readOnly: true) }
    func test_locked_copyFirst_bin() throws { try run(.copyFirst, .bin, readOnly: true) }
    func test_locked_copyFirst_add() throws { try run(.copyFirst, .add, readOnly: true) }
    func test_locked_copyFirst_edit() throws { try run(.copyFirst, .edit, readOnly: true) }
    func test_locked_copyFirst_rename() throws { try run(.copyFirst, .rename, readOnly: true) }
    func test_locked_copyFirst_deleteTag() throws { try run(.copyFirst, .deleteTag, readOnly: true) }
    func test_locked_copyFirst_merge() throws { try run(.copyFirst, .merge, readOnly: true) }
    func test_locked_copyFirst_empty() throws { try run(.copyFirst, .empty, readOnly: true) }
    func test_locked_copyAfter_star() throws { try run(.copyAfter, .star, readOnly: true) }
    func test_locked_copyAfter_bin() throws { try run(.copyAfter, .bin, readOnly: true) }
    func test_locked_copyAfter_add() throws { try run(.copyAfter, .add, readOnly: true) }
    func test_locked_copyAfter_edit() throws { try run(.copyAfter, .edit, readOnly: true) }
    func test_locked_copyAfter_rename() throws { try run(.copyAfter, .rename, readOnly: true) }
    func test_locked_copyAfter_deleteTag() throws { try run(.copyAfter, .deleteTag, readOnly: true) }
    func test_locked_copyAfter_merge() throws { try run(.copyAfter, .merge, readOnly: true) }
    func test_locked_copyAfter_empty() throws { try run(.copyAfter, .empty, readOnly: true) }
    func test_locked_fresh_star() throws { try run(.fresh, .star, readOnly: true) }
    func test_locked_fresh_bin() throws { try run(.fresh, .bin, readOnly: true) }
    func test_locked_fresh_add() throws { try run(.fresh, .add, readOnly: true) }
    func test_locked_fresh_edit() throws { try run(.fresh, .edit, readOnly: true) }
    func test_locked_fresh_rename() throws { try run(.fresh, .rename, readOnly: true) }
    func test_locked_fresh_deleteTag() throws { try run(.fresh, .deleteTag, readOnly: true) }
    func test_locked_fresh_merge() throws { try run(.fresh, .merge, readOnly: true) }
    func test_locked_fresh_empty() throws { try run(.fresh, .empty, readOnly: true) }
}
