import Foundation

/// A saved quote, and the same quote in a file that says more or something else.
public struct Difference: Equatable, Sendable {
    /// Of the saved quote.
    public let id: UUID
    public let saved: QuoteDraft
    public let file: QuoteDraft
    /// What only the file has: parts that are empty in the saved quote, and tags.
    public private(set) var missing = QuoteDraft()
    /// What the file has where the saved quote says something else.
    public private(set) var other = QuoteDraft()

    /// Nil when the file has nothing that the saved quote lacks.
    public init?(id: UUID, saved: QuoteDraft, file: QuoteDraft) {
        self.id = id
        self.saved = saved.cleaned
        self.file = file.cleaned
        for part in QuoteDraft.parts where !self.file[keyPath: part].isEmpty && self.file[keyPath: part] != self.saved[keyPath: part] {
            if self.saved[keyPath: part].isEmpty {
                missing[keyPath: part] = self.file[keyPath: part]
            } else {
                other[keyPath: part] = self.file[keyPath: part]
            }
        }
        let tags = Set(self.saved.tags.map(TagName.key))
        missing.tags = self.file.tags.filter { !tags.contains(TagName.key($0)) }
        if count == 0 { return nil }
    }

    public var hasMissing: Bool { missing != QuoteDraft() }

    /// How many details differ.
    var count: Int {
        QuoteDraft.parts.count { !missing[keyPath: $0].isEmpty || !other[keyPath: $0].isEmpty } + missing.tags.count
    }
}
