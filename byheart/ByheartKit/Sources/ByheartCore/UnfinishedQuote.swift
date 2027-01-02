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
        var fits = true
        for part in [\QuoteDraft.text, \.author, \.source, \.page, \.note] {
            let (mine, before, now) = (draft.cleaned[keyPath: part], original.cleaned[keyPath: part], saved[keyPath: part])
            if mine == before || mine == now {
                draft[keyPath: part] = now
            } else if now != before {
                fits = false
                continue
            }
            original[keyPath: part] = now
        }
        let before = Set(original.tags.map(TagName.key)), mine = Set(draft.tags.map(TagName.key))
        let removed = before.subtracting(mine)
        let added = draft.tags.filter { !before.contains(TagName.key($0)) }
        draft.tags = TagName.unique(saved.tags.filter { !removed.contains(TagName.key($0)) } + added)
        original.tags = saved.tags
        return fits
    }
}
