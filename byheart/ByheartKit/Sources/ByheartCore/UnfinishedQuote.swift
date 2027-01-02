import Foundation

/// Everything in an open form, including a tag that is only half typed.
public struct UnfinishedQuote: Codable, Equatable, Identifiable, Sendable {
    /// Of the quote this changes, or of the one it will become. After a save, that shows there is nothing left to do.
    public let id: UUID
    public var draft: QuoteDraft
    public var typedTag = ""
    /// What the form started from.
    private var original: QuoteDraft

    public init(id: UUID = UUID(), from original: QuoteDraft = QuoteDraft()) {
        self.id = id
        self.original = original
        draft = original
    }

    /// What saving it now would store. A tag still in the text box counts, so nobody loses one by not pressing return.
    public var entry: QuoteDraft {
        var entry = draft
        entry.tags += typedTag.split(separator: ",").map(String.init)
        return entry.cleaned
    }

    /// Whether saving it would store anything new.
    public var isChanged: Bool { entry != original.cleaned }

    /// Takes over what changed in the saved quote in the meantime, and keeps every change that was made here.
    /// False when both changed the same part. Then this one stays as it is, and a person has to pick.
    public mutating func follow(_ saved: QuoteDraft) -> Bool {
        let (mine, before, now) = (draft.cleaned, original.cleaned, saved.cleaned)
        var fits = true
        for part in [\QuoteDraft.text, \.author, \.source, \.page, \.note] {
            if [before[keyPath: part], now[keyPath: part]].contains(mine[keyPath: part]) {
                draft[keyPath: part] = now[keyPath: part]
            } else if before[keyPath: part] != now[keyPath: part] {
                fits = false
                continue
            }
            original[keyPath: part] = now[keyPath: part]
        }
        let old = Set(before.tags.map(TagName.key)), kept = Set(mine.tags.map(TagName.key))
        let removed = old.subtracting(kept)
        let added = mine.tags.filter { !old.contains(TagName.key($0)) }
        draft.tags = TagName.unique(now.tags.filter { !removed.contains(TagName.key($0)) } + added)
        original.tags = now.tags
        return fits
    }
}
