import ByheartCore
import SwiftUI

/// The full quote with its details underneath.
public struct QuoteReader: View {
    @Environment(\.byheartPalette) private var palette
    private let quote: QuoteDraft
    private let topics: String
    private let tags: [(name: String, hex: String)]
    private let dateAdded: Date?

    public init(_ quote: Quote) {
        self.quote = quote.draft
        topics = ""
        tags = quote.sortedTags.map { ($0.name, $0.colorHex) }
        dateAdded = quote.dateAdded
    }

    /// One that is not in the library yet.
    public init(_ new: CatalogQuote, topics: [String]) {
        quote = QuoteDraft(text: new.text, author: new.author, source: new.source)
        self.topics = topics.joined(separator: ", ")
        tags = []
        dateAdded = nil
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(quote.text)
                    .font(.geist(22))
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("quote-text")
                VStack(alignment: .leading, spacing: 0) {
                    detail("Author", quote.author)
                    detail("Source", quote.source)
                    detail("Page", quote.page)
                    detail("Note", quote.note)
                    detail("Topics", topics)
                    if !tags.isEmpty {
                        row("Tags") {
                            FlowLayout {
                                ForEach(tags, id: \.name) { TagLabel($0.name, hex: $0.hex) }
                            }
                        }
                    }
                    if let dateAdded {
                        row("Added") { Text(dateAdded, format: .dateTime.day().month(.wide).year()) }
                    }
                }
                .overlay(alignment: .top) { Hairline() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .primerScreen()
    }

    @ViewBuilder
    private func detail(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            row(label) { Text(value).textSelection(.enabled) }
        }
    }

    private func row(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(palette.textMuted).frame(minWidth: 56, alignment: .leading)
            value().frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.geist(15))
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
    }
}
