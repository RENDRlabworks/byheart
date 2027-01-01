import ByheartCore
import Darwin
import SwiftData
import XCTest
@testable import ByheartKit

/// Temporary. Prints what SwiftData does after a save that really failed.
@MainActor
final class SaveProbe: XCTestCase {
    private let schema = Schema([Quote.self, Tag.self])
    private var url: URL!

    override func setUp() async throws {
        url = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        try autoreleasepool {
            let library = Library(try open().mainContext)
            try library.add(QuoteDraft(text: "One", tags: ["life", "work"]))
            try library.add(QuoteDraft(text: "Two", tags: ["work"]))
        }
    }

    private func open(allowsSave: Bool = true) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, allowsSave: allowsSave, cloudKitDatabase: .none))
    }

    private func say(_ text: String, line: UInt = #line) {
        print("PROBE \(name.split(separator: " ").last ?? "") \(line): \(text)")
    }

    private func state(_ context: ModelContext) -> String {
        "changes=\(context.hasChanges) ins=\(context.insertedModelsArray.count) upd=\(context.changedModelsArray.count) del=\(context.deletedModelsArray.count)"
    }

    private func texts(_ context: ModelContext) -> String {
        let quotes = (try? context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.text)]))) ?? []
        return quotes.map { "\($0.text)\($0.isFavorite ? "*" : "")" }.joined(separator: ",") + " count=\((try? context.fetchCount(FetchDescriptor<Quote>())) ?? -1)"
    }

    private func tags(_ context: ModelContext) -> String {
        let quotes = (try? context.fetch(FetchDescriptor<Quote>(sortBy: [SortDescriptor(\.text)]))) ?? []
        return quotes.map { "\($0.text)=\($0.sortedTags.map(\.name))" }.joined(separator: " ") + " all=\(((try? context.fetch(FetchDescriptor<Tag>())) ?? []).map(\.name).sorted())"
    }

    private func first(_ context: ModelContext) throws -> Quote {
        try XCTUnwrap(context.fetch(FetchDescriptor<Quote>()).first { $0.text == "One" })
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

    private func save(_ context: ModelContext) {
        do { try context.save(); say("save worked") } catch { say("save threw \((error as NSError).domain) \((error as NSError).code): \(error.localizedDescription)") }
    }

    func testFavoriteReadOnly() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let quote = try first(context)
        quote.isFavorite = true
        say("before \(state(context))")
        save(context)
        say("after save \(state(context)) value=\(quote.isFavorite) \(texts(context))")
        context.rollback()
        say("after rollback \(state(context)) value=\(quote.isFavorite) \(texts(context))")
        quote.isFavorite = false
        say("by hand \(state(context)) value=\(quote.isFavorite) \(texts(context))")
        context.rollback()
        say("rollback again \(state(context)) value=\(quote.isFavorite) \(texts(context))")
    }

    func testFavoriteByHandFirst() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let quote = try first(context)
        quote.isFavorite = true
        save(context)
        quote.isFavorite = false
        say("by hand \(state(context)) value=\(quote.isFavorite) \(texts(context))")
        context.rollback()
        say("rollback \(state(context)) value=\(quote.isFavorite) \(texts(context))")
    }

    func testInsertReadOnly() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let quote = Quote()
        quote.text = "Ghost"
        context.insert(quote)
        save(context)
        say("after save \(state(context)) \(texts(context))")
        context.rollback()
        say("after rollback \(state(context)) \(texts(context)) context=\(quote.modelContext != nil)")
        context.delete(quote)
        say("after delete \(state(context)) \(texts(context))")
        context.rollback()
        say("rollback again \(state(context)) \(texts(context))")
    }

    func testInsertDeletedFirst() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let quote = Quote()
        quote.text = "Ghost"
        context.insert(quote)
        save(context)
        context.delete(quote)
        say("after delete \(state(context)) \(texts(context))")
        context.rollback()
        say("rollback \(state(context)) \(texts(context))")
    }

    func testInsertWithTagsDeletedFirst() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let known = try XCTUnwrap(context.fetch(FetchDescriptor<Tag>()).first { $0.name == "life" })
        let quote = Quote(), tag = Tag(name: "new", colorHex: "d73a4a")
        quote.text = "Ghost"
        context.insert(quote)
        context.insert(tag)
        quote.tags = [known, tag]
        save(context)
        say("after save \(state(context))")
        context.delete(quote)
        context.delete(tag)
        say("after delete \(state(context)) \(texts(context))")
        say(tags(context))
        context.rollback()
        say("rollback \(state(context)) \(texts(context))")
        say(tags(context))
    }

    func testDeleteTagReadOnly() throws {
        let box = try open(allowsSave: false), context = box.mainContext
        let tag = try XCTUnwrap(context.fetch(FetchDescriptor<Tag>()).first { $0.name == "work" })
        context.delete(tag)
        save(context)
        say("after save \(state(context))")
        context.rollback()
        say("after rollback \(state(context)) context=\(tag.modelContext != nil)")
        say(tags(context))
    }

    func testFullFavorite() throws {
        let box = try open(), context = box.mainContext
        let quote = try first(context)
        quote.isFavorite = true
        full { save(context) }
        say("after save \(state(context)) value=\(quote.isFavorite)")
        context.rollback()
        say("after rollback \(state(context)) value=\(quote.isFavorite) \(texts(context))")
        say("stored \(texts(ModelContext(box)))")
        quote.isFavorite = true
        say("again \(state(context))")
        save(context)
        say("stored \(texts(ModelContext(box)))")
    }

    func testFullInsertThenFreshContext() throws {
        let box = try open(), context = box.mainContext
        full { try? Library(context).add(QuoteDraft(text: "Ghost", tags: ["life", "new"])) }
        say("after library \(state(context))")
        let fresh = ModelContext(box)
        say("fresh \(texts(fresh)) \(tags(fresh))")
        try Library(fresh).add(QuoteDraft(text: "Three", tags: ["life", "new"]))
        try Library(fresh).setFavorite(true, for: first(fresh))
        say("fresh \(texts(fresh)) \(tags(fresh))")
        say("stored \(tags(ModelContext(box)))")
        say("main \(state(context)) \(texts(context))")
    }

    /// Does the main context see what another context of the same store saves?
    func testAnotherContextSaves() async throws {
        let box = try open(), context = box.mainContext
        let quote = try first(context), two = try XCTUnwrap(context.fetch(FetchDescriptor<Quote>()).first { $0.text == "Two" })
        say("main \(texts(context)) \(tags(context))")
        let other = ModelContext(box), library = Library(other)
        try library.setFavorite(true, for: first(other))
        say("favorite: value=\(quote.isFavorite) \(texts(context))")
        try await Task.sleep(for: .milliseconds(300))
        say("favorite later: value=\(quote.isFavorite) \(texts(context))")
        try library.add(QuoteDraft(text: "Three", tags: ["new"]))
        say("add: \(texts(context)) \(tags(context))")
        try library.update(first(other), with: QuoteDraft(text: "One", tags: ["calm"]))
        say("tags: \(quote.sortedTags.map(\.name)) \(tags(context))")
        other.delete(try XCTUnwrap(other.fetch(FetchDescriptor<Quote>()).first { $0.text == "Two" }))
        try other.save()
        say("erase: \(texts(context)) context=\(two.modelContext != nil)")
        try await Task.sleep(for: .milliseconds(300))
        say("later: \(texts(context)) \(tags(context)) \(state(context))")
        quote.isFavorite = false
        save(context)
        say("main saves after: \(texts(ModelContext(box)))")
    }

    /// Does a failed save in another context leave the main one alone?
    func testAnotherContextFails() throws {
        let box = try open(), context = box.mainContext
        let quote = try first(context)
        full { try? Library(ModelContext(box)).add(QuoteDraft(text: "Ghost", tags: ["life", "new"])) }
        let other = ModelContext(box)
        full { try? Library(other).setFavorite(true, for: first(other)) }
        say("main \(state(context)) value=\(quote.isFavorite) \(texts(context)) \(tags(context))")
        try Library(ModelContext(box)).add(QuoteDraft(text: "Three", tags: ["life", "new"]))
        say("main \(texts(context)) \(tags(context))")
    }
}
