import Foundation

/// How the library is sorted.
public enum QuoteOrder: String, CaseIterable, Sendable {
    case newest, oldest, author

    public static let key = "byheartOrder"

    /// Takes the items newest first. Quotes by one author stay newest first, and those without one go last.
    public func sorted<Item>(_ items: [Item], author: (Item) -> String) -> [Item] {
        switch self {
        case .newest: return items
        case .oldest: return items.reversed()
        case .author:
            return items.enumerated().map { (place: $0.offset, author: author($0.element), item: $0.element) }
                .sorted { first, second in
                    guard first.author.isEmpty == second.author.isEmpty else { return second.author.isEmpty }
                    let order = first.author.localizedStandardCompare(second.author)
                    return order == .orderedSame ? first.place < second.place : order == .orderedAscending
                }
                .map(\.item)
        }
    }
}
