import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI

struct TrashScreen: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.modelContext) private var context
    @Query(Library.recentlyDeleted) private var quotes: [Quote]
    @State private var isConfirming = false
    @State private var problem: Problem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if quotes.isEmpty {
                    empty
                } else {
                    Text("Quotes stay here for \(Trash.days) days, then they are gone for good.")
                        .font(.geist(14))
                        .lineSpacing(2)
                        .foregroundStyle(palette.textMuted)
                    list
                    Button("Delete all now") { isConfirming = true }.buttonStyle(PrimerButtonStyle(.danger, fillsWidth: true))
                }
            }
            .padding(16)
        }
        .showing(problem)
        .primerScreen()
        .navigationTitle("Recently Deleted")
        .sheet(isPresented: $isConfirming) {
            ConfirmSheet(
                title: quotes.count == 1 ? "Delete this quote for good?" : "Delete \(quotes.count) quotes for good?",
                message: "This cannot be undone.", action: "Delete for good"
            ) {
                attempt(quotes.count == 1 ? "This quote could not be deleted." : "These quotes could not be deleted.") {
                    try Library(context).emptyTrash(onlyExpired: false)
                }
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            Text(quotes.count == 1 ? "1 deleted quote" : "\(quotes.count) deleted quotes")
                .font(.geist(13, .semibold))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(palette.header)
            LazyVStack(spacing: 0) {
                ForEach(quotes.sorted { ($0.dateDeleted ?? .distantPast) > ($1.dateDeleted ?? .distantPast) }) { row($0) }
            }
        }
        .primerBox()
    }

    private func row(_ quote: Quote) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(TextFold.singleLine(quote.text)).font(.geist(15)).lineSpacing(3).lineLimit(3)
                Text(details(of: quote)).font(.geist(13)).foregroundStyle(palette.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Put back") {
                attempt("This quote could not be put back.") { try Library(context).putBack(quote) }
            }
            .buttonStyle(PrimerButtonStyle())
            .accessibilityLabel("Put back, \(TextFold.singleLine(quote.text))")
            .accessibilityIdentifier("put-back")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Hairline() }
    }

    private func attempt(_ message: String, change: @escaping () throws -> Void) {
        Problem.attempt(message, report: { problem = $0 }, change: change)
    }

    private func details(of quote: Quote) -> String {
        let days = Trash.daysLeft(since: quote.dateDeleted ?? .now)
        let left = days == 1 ? "1 day left" : "\(days) days left"
        return quote.author.isEmpty ? left : "\(quote.author) \u{00B7} \(left)"
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Text("Nothing here").font(.geist(16, .semibold))
            Text("Quotes you delete wait here for \(Trash.days) days, in case you want them back.")
                .font(.geist(14))
                .lineSpacing(2)
                .foregroundStyle(palette.textMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 40)
        .primerBox()
    }
}
