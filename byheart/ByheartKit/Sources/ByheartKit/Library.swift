import ByheartCore
import Foundation
import SwiftData

/// Every change to the library goes through here, from the app and the share extension alike.
///
/// Tag membership is always read from `Quote.tags`. The other side, `Tag.quotes`, can be out of
/// date for a while after the share extension saves from its own process.
@MainActor
public struct Library {
    let context: ModelContext

    public init(_ context: ModelContext) {
        self.context = context
    }

    // MARK: Reading

    /// The library as the reader sees it, without what is in Recently Deleted.
    public static var newestFirst: FetchDescriptor<Quote> {
        descriptor(#Predicate<Quote> { $0.dateDeleted == nil })
    }

    public static var recentlyDeleted: FetchDescriptor<Quote> {
        descriptor(#Predicate<Quote> { $0.dateDeleted != nil })
    }

    private static func descriptor(_ predicate: Predicate<Quote>? = nil) -> FetchDescriptor<Quote> {
        var descriptor = FetchDescriptor<Quote>(predicate: predicate, sortBy: [SortDescriptor(\.dateAdded, order: .reverse)])
        descriptor.relationshipKeyPathsForPrefetching = [\.tags]
        return descriptor
    }

    public func quote(_ id: UUID) throws -> Quote? {
        try context.fetch(FetchDescriptor<Quote>(predicate: #Predicate<Quote> { $0.uuid == id })).first
    }

    public static func tagCounts(in quotes: [Quote]) -> [UUID: Int] {
        quotes.reduce(into: [:]) { counts, quote in
            for tag in quote.tags ?? [] { counts[tag.uuid, default: 0] += 1 }
        }
    }

    /// Existing tags for autocomplete, most used first.
    public func tagChoices() -> [TagChoice] {
        let counts = Self.tagCounts(in: (try? context.fetch(Self.newestFirst)) ?? [])
        return ((try? tags()) ?? []).map { TagChoice(name: $0.name, hex: $0.colorHex, count: counts[$0.uuid, default: 0]) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    /// A saved quote with the same words, ignoring case, accents, punctuation and spacing, or with the same id.
    public func duplicate(of text: String, id: UUID? = nil, besides quote: Quote? = nil) throws -> Quote? {
        let key = TextFold.duplicateKey(text)
        return try context.fetch(Self.newestFirst).first {
            $0.uuid != quote?.uuid && ($0.uuid == id || TextFold.duplicateKey($0.text) == key)
        }
    }

    /// The latest quote that was left in the share sheet. iOS can close that right after it saved,
    /// so one that is in the library has nothing left to finish.
    public func leftInShareSheet(_ drafts: DraftStore = .shared) -> UnfinishedQuote? {
        for left in drafts.leftInShareSheet() {
            guard (try? quote(left.id)) != nil else { return left }
            drafts.forget(.share(left.id))
        }
        return nil
    }

    public func tag(named name: String) throws -> Tag? {
        let key = TagName.key(name)
        return try tags().first { TagName.key($0.name) == key }
    }

    /// True when another process, meaning the share extension, saved quotes this context has not loaded.
    public func isBehind(showing count: Int) -> Bool {
        let stored = try? ModelContext(context.container).fetchCount(FetchDescriptor<Quote>(predicate: #Predicate<Quote> { $0.dateDeleted == nil }))
        return stored != nil && stored != count
    }

    private func tags() throws -> [Tag] {
        try context.fetch(FetchDescriptor<Tag>())
    }

    // MARK: Quotes

    /// Adds a quote from the collection under the id it has there. One that was deleted comes back.
    @discardableResult
    public func add(_ new: CatalogQuote, tags: [String]) throws -> Quote {
        if let known = try quote(new.id) {
            if known.dateDeleted != nil { try putBack(known) }
            return known
        }
        return try add(QuoteDraft(text: new.text, author: new.author, source: new.source, tags: tags), id: new.id)
    }

    @discardableResult
    public func add(_ draft: QuoteDraft, id: UUID = UUID()) throws -> Quote {
        try saving {
            let quote = Quote(uuid: id)
            context.insert(quote)
            var shelf = TagShelf(try tags(), context)
            apply(draft.cleaned, to: quote, using: &shelf)
            return quote
        }
    }

    public func update(_ quote: Quote, with draft: QuoteDraft) throws {
        // Saved as it was, so an export still has all of it.
        guard draft.cleaned != quote.draft else { return }
        try saving {
            var shelf = TagShelf(try tags(), context)
            apply(draft.cleaned, to: quote, using: &shelf)
        }
    }

    public func setFavorite(_ isFavorite: Bool, for quote: Quote) throws {
        try saving { quote.isFavorite = isFavorite }
    }

    /// Moves the quote to Recently Deleted, where it stays for `Trash.days`.
    public func delete(_ quote: Quote, now: Date = .now) throws {
        try saving { quote.dateDeleted = now }
    }

    public func putBack(_ quote: Quote) throws {
        try saving { quote.dateDeleted = nil }
    }

    /// Removes quotes for good: those whose wait is over, or everything in Recently Deleted.
    /// Changes to them that were never saved go too.
    public func emptyTrash(onlyExpired: Bool, now: Date = .now, drafts: DraftStore = .shared) throws {
        let gone = try context.fetch(Self.recentlyDeleted).filter { quote in
            guard let deleted = quote.dateDeleted else { return false }
            return !onlyExpired || Trash.daysLeft(since: deleted, now: now) == 0
        }
        guard !gone.isEmpty else { return }
        let ids = gone.map(\.uuid)
        // An export leaves these out, so it has missed nothing.
        try saving(countsAsChange: false) {
            for quote in gone { context.delete(quote) }
        }
        for id in ids { drafts.forget(.edit(id)) }
    }

    private func apply(_ draft: QuoteDraft, to quote: Quote, using shelf: inout TagShelf) {
        quote.text = draft.text
        quote.author = draft.author
        quote.source = draft.source
        quote.page = draft.page
        quote.note = draft.note
        quote.tags = draft.tags.map { shelf.tag(named: $0) }
    }

    // MARK: Tags

    public func update(_ tag: Tag, name: String, colorHex: String) throws {
        let name = TagName.clean(name)
        guard (name, colorHex) != (tag.name, tag.colorHex) else { return }
        try saving {
            tag.name = name
            tag.colorHex = colorHex
        }
    }

    public func delete(_ tag: Tag) throws {
        guard tag.isStored else { return }
        try saving {
            // Quotes in Recently Deleted count too, or they would come back with a tag that is gone.
            for quote in try context.fetch(Self.descriptor()) where quote.has(tag) {
                quote.tags?.removeAll { $0.uuid == tag.uuid }
            }
            context.delete(tag)
        }
    }

    public func merge(_ tag: Tag, into target: Tag) throws {
        guard tag.isStored, tag.uuid != target.uuid else { return }
        try saving { try move(from: tag, to: target) }
    }

    private func move(from tag: Tag, to target: Tag) throws {
        for quote in try context.fetch(Self.descriptor()) where quote.has(tag) {
            quote.tags?.removeAll { $0.uuid == tag.uuid }
            if !quote.has(target) { quote.tags?.append(target) }
        }
        context.delete(tag)
    }

    /// Two phones can each create the same tag before they sync. Without unique constraints both
    /// copies arrive, so they are folded together here. Every device keeps the lowest id, which
    /// means they agree on the survivor without talking to each other.
    public func mergeRepeatedTags() throws {
        let repeated = Dictionary(grouping: try tags()) { TagName.key($0.name) }.values.filter { $0.count > 1 }
        guard !repeated.isEmpty else { return }
        try saving {
            for group in repeated {
                let ordered = group.sorted { $0.uuid.uuidString < $1.uuid.uuidString }
                for extra in ordered.dropFirst() { try move(from: extra, to: ordered[0]) }
            }
        }
    }

    // MARK: Export and import

    public func backup() throws -> Backup {
        Backup(
            // Before reading, so that a change from the share sheet in the meantime counts as a later one.
            exportedAt: .now,
            tags: try tags().map { Backup.Tag(name: $0.name, color: $0.colorHex) },
            quotes: try context.fetch(Self.newestFirst).map { quote in
                Backup.Quote(
                    id: quote.uuid, text: quote.text, author: quote.author, source: quote.source, page: quote.page,
                    note: quote.note, tags: quote.sortedTags.map(\.name), dateAdded: quote.dateAdded, favorite: quote.isFavorite
                )
            }
        )
    }

    public struct ImportResult: Equatable, Sendable {
        public let added: Int
        public let alreadySaved: Int
        /// Quotes of which the file has more, or something else.
        public var differences: [Difference] = []
    }

    /// Adds quotes that are missing and never changes or removes what is already saved.
    /// A quote that is in Recently Deleted counts as missing and is put back.
    public func restore(_ backup: Backup) throws -> ImportResult {
        try saving {
            let saved = try context.fetch(Self.descriptor())
            let plan = backup.plan(for: saved.map { Backup.Saved(id: $0.uuid, draft: $0.draft, isDeleted: $0.dateDeleted != nil) })
            let byID = Self.byID(saved)
            for id in plan.deleted { byID[id]?.dateDeleted = nil }
            var shelf = TagShelf(try tags(), context)
            for tag in backup.tags where !TagName.clean(tag.name).isEmpty {
                _ = shelf.tag(named: tag.name, colorHex: tag.color)
            }
            for item in plan.new {
                let quote = Quote(uuid: item.id, dateAdded: item.dateAdded)
                context.insert(quote)
                quote.isFavorite = item.favorite
                apply(item.draft.cleaned, to: quote, using: &shelf)
            }
            return ImportResult(added: plan.new.count + plan.deleted.count, alreadySaved: plan.alreadySaved, differences: plan.differences)
        }
    }

    /// Fills what is empty and adds tags, and leaves everything else as it is. Returns what still differs.
    public func addMissing(from differences: [Difference]) throws -> [Difference] {
        try saving {
            let byID = Self.byID(try context.fetch(Self.newestFirst))
            var shelf = TagShelf(try tags(), context)
            return differences.compactMap { found in
                // Compared again, because the quote can have changed since.
                guard let quote = byID[found.id], let now = Difference(id: found.id, saved: quote.draft, file: found.file) else { return nil }
                if !now.missing.author.isEmpty { quote.author = now.missing.author }
                if !now.missing.source.isEmpty { quote.source = now.missing.source }
                if !now.missing.page.isEmpty { quote.page = now.missing.page }
                if !now.missing.note.isEmpty { quote.note = now.missing.note }
                if !now.missing.tags.isEmpty { quote.tags = (quote.tags ?? []) + now.missing.tags.map { shelf.tag(named: $0) } }
                return Difference(id: found.id, saved: quote.draft, file: found.file)
            }
        }
    }

    /// Two phones can each import the same quote before they sync. Then one of the two will do.
    private static func byID(_ quotes: [Quote]) -> [UUID: Quote] {
        Dictionary(quotes.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Writes to disk straight away, or puts everything back when that fails.
    /// Remembers when, for the reminder to export.
    private func saving<Result>(countsAsChange: Bool = true, _ change: () throws -> Result) throws -> Result {
        try Self.checkRoom()
        do {
            let result = try change()
            let isChange = countsAsChange && context.hasChanges
            try Self.save(context)
            if isChange { ByheartTheme.defaults.set(Date.now.timeIntervalSince1970, forKey: BackupReminder.lastChangeKey) }
            return result
        } catch {
            undo()
            throw error
        }
    }

    /// Stops a change on a full disk before it is made. There, a save that fails is the end of it:
    /// iOS cannot open the store again, not even to read, and the next look at a quote ends the app.
    /// 5 MB is room for a change to thousands of quotes at once.
    static func askForRoom(in folder: URL = .temporaryDirectory) throws {
        let file = folder.appending(path: "room")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try Data(count: 5_000_000).write(to: file)
        } catch let error as CocoaError where error.code != .fileWriteOutOfSpace {
            // That says nothing about the store, so the change can go ahead.
        }
    }

    /// A rollback alone is not enough. Until they are read again, quotes and tags keep what was not saved,
    /// and looking at a quote that was never stored ends the app. Reading them once still leaves some of it.
    private func undo() {
        context.rollback()
        for _ in 1...2 {
            _ = try? context.fetch(FetchDescriptor<Quote>())
            _ = try? context.fetch(FetchDescriptor<Tag>())
        }
    }

    #if DEBUG
    /// Tests replace these to have a change turned down, before it is made or when it is saved.
    static var checkRoom: @MainActor () throws -> Void = { try askForRoom() }
    public static var save: (ModelContext) throws -> Void = { try $0.save() }
    #else
    static func checkRoom() throws { try askForRoom() }
    private static func save(_ context: ModelContext) throws { try context.save() }
    #endif
}

public struct TagChoice: Equatable, Sendable {
    public let name: String
    public let hex: String
    public let count: Int
}

private extension Quote {
    func has(_ tag: Tag) -> Bool {
        tags?.contains { $0.uuid == tag.uuid } ?? false
    }
}

private extension Tag {
    /// False once its deletion was saved, when there is nothing left to change.
    var isStored: Bool { modelContext != nil }
}

/// Finds tags by name and creates the missing ones, each with the least used colour.
@MainActor
private struct TagShelf {
    private var byKey: [String: Tag]
    private var colors: [String]
    private let context: ModelContext

    init(_ tags: [Tag], _ context: ModelContext) {
        byKey = Dictionary(tags.map { (TagName.key($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        colors = tags.map(\.colorHex)
        self.context = context
    }

    mutating func tag(named name: String, colorHex: String? = nil) -> Tag {
        let key = TagName.key(name)
        if let tag = byKey[key] { return tag }
        let given = colorHex.flatMap { RGB(hex: $0) == nil ? nil : $0.replacingOccurrences(of: "#", with: "").lowercased() }
        let tag = Tag(name: TagName.clean(name), colorHex: given ?? LabelPalette.pick(avoiding: colors))
        context.insert(tag)
        byKey[key] = tag
        colors.append(tag.colorHex)
        return tag
    }
}
