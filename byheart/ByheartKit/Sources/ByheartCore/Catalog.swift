import Foundation

/// The collection of quotes to discover. It ships with the app, and a newer one can be downloaded.
public struct Catalog: Codable, Equatable, Sendable {
    public struct Topic: Codable, Equatable, Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// Raised only when older versions of the app could not read the file any more.
    public static let format = 1

    public let format: Int
    public let version: Int
    public let topics: [Topic]
    public let quotes: [CatalogQuote]

    public init(version: Int = 0, topics: [Topic] = [], quotes: [CatalogQuote] = []) {
        format = Self.format
        self.version = version
        self.topics = topics
        self.quotes = quotes
    }

    /// Nil for anything that is not a complete collection, such as an error page or half a download.
    public init?(_ data: Data) {
        guard let read = try? JSONDecoder().decode(Catalog.self, from: data), read.isUsable else { return nil }
        self = read
    }

    private var isUsable: Bool {
        let known = Set(topics.map(\.id))
        return format == Self.format && !quotes.isEmpty && known.count == topics.count && Set(quotes.map(\.id)).count == quotes.count
            && quotes.allSatisfy { quote in
                (1...600).contains(quote.text.count) && !quote.author.isEmpty && !quote.topics.isEmpty && known.isSuperset(of: quote.topics)
            }
    }

    public func quote(_ id: UUID) -> CatalogQuote? { quotes.first { $0.id == id } }

    public func topicNames(of quote: CatalogQuote) -> [String] {
        topics.filter { quote.topics.contains($0.id) }.map(\.name)
    }

    /// The quotes to pick from, without the ones the reader already has. `picked` is empty for every topic,
    /// and `today` stays even after it was added.
    public func fresh(topics picked: Set<String>, saved: [(id: UUID, text: String)], today: UUID?) -> [CatalogQuote] {
        // Topics that no longer exist must not leave the reader with nothing.
        let picked = picked.intersection(topics.map(\.id))
        let ids = Set(saved.map(\.id)), texts = Set(saved.map { TextFold.duplicateKey($0.text) })
        return quotes.filter { quote in
            guard picked.isEmpty || !picked.isDisjoint(with: quote.topics) else { return false }
            return ids.contains(quote.id) ? quote.id == today : !texts.contains(TextFold.duplicateKey(quote.text))
        }
    }
}

public struct CatalogQuote: Codable, Equatable, Identifiable, Sendable {
    /// The quote keeps this when it is added to the library, so the two are known to be the same.
    public let id: UUID
    public let text: String
    public let author: String
    public let source: String
    public let topics: [String]

    public init(id: UUID, text: String, author: String, source: String = "", topics: [String]) {
        self.id = id
        self.text = text
        self.author = author
        self.source = source
        self.topics = topics
    }

    public var shareText: String { QuoteDraft(text: text, author: author, source: source).shareText }
}

/// Where the quote of the day comes from.
public enum DailySource: String, CaseIterable, Sendable {
    case new, library, both

    public var title: String {
        switch self {
        case .new: "New quotes"
        case .library: "My library"
        case .both: "Both"
        }
    }
}

/// The picked topics as one string, because settings cannot hold a set. Empty means every topic.
public struct TopicPicks: RawRepresentable, Equatable, Sendable {
    public var ids: Set<String>

    public init(_ ids: Set<String> = []) { self.ids = ids }
    public init(rawValue: String) { ids = Set(rawValue.split(separator: ",").map(String.init)) }
    public var rawValue: String { ids.sorted().joined(separator: ",") }
}
