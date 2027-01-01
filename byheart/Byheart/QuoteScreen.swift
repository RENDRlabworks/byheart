import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI

struct QuoteScreen: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var matches: [Quote]
    @State private var isEditing = false
    @State private var isConfirming = false
    @State private var isDeleting = false
    @State private var copies = 0
    @State private var justCopied = false
    @State private var problem: Problem?
    /// The same quote in the collection, shown while it is not in the library.
    private let new: CatalogQuote?
    private let topics: [String]
    private let add: (CatalogQuote) throws -> Void
    private let share: (SharedQuote) -> Void
    private let delete: (Quote) -> Void

    init(
        id: UUID, new: CatalogQuote?, topics: [String], add: @escaping (CatalogQuote) throws -> Void,
        share: @escaping (SharedQuote) -> Void, delete: @escaping (Quote) -> Void
    ) {
        self.new = new
        self.topics = topics
        self.add = add
        self.share = share
        self.delete = delete
        _matches = Query(filter: #Predicate<Quote> { $0.uuid == id })
    }

    var body: some View {
        Group {
            if let quote = matches.first, quote.dateDeleted == nil || isDeleting {
                QuoteReader(quote)
                    .showing(problem)
                    .safeAreaInset(edge: .bottom, spacing: 0) { actions { buttons(quote) } }
                    .sheet(isPresented: $isEditing) {
                        QuoteForm(.edit(quote)) { isEditing = false }
                    }
                    .sheet(isPresented: $isConfirming) {
                        ConfirmSheet(title: "Delete this quote?", message: "You can put it back from Recently Deleted for \(Trash.days) days.", action: "Delete quote") {
                            isDeleting = true
                            dismiss()
                        }
                    }
                    // Deleting after the screen has slid away keeps it from going blank on the way out.
                    .onDisappear {
                        if isDeleting { delete(quote) }
                    }
                    .toolbar {
                        FlatToolbarItem(.topBarTrailing) {
                            Button { flipFavorite(quote) } label: {
                                Label(quote.isFavorite ? "Remove favorite" : "Favorite", systemImage: quote.isFavorite ? "star.fill" : "star")
                            }
                        }
                    }
                    .sensoryFeedback(.selection, trigger: quote.isFavorite)
            } else if let new {
                QuoteReader(new, topics: topics).showing(problem).safeAreaInset(edge: .bottom, spacing: 0) { actions { buttons(new) } }
            } else {
                Text("This quote was deleted.").foregroundStyle(palette.textMuted).primerScreen()
            }
        }
        .navigationTitle("Quote")
        .sensoryFeedback(.success, trigger: copies)
    }

    private func flipFavorite(_ quote: Quote) {
        let isFavorite = !quote.isFavorite
        attempt("This favorite could not be changed.") { try Library(context).setFavorite(isFavorite, for: quote) }
    }

    private func attempt(_ message: String, change: @escaping () throws -> Void) {
        Problem.attempt(message, report: { problem = $0 }, change: change)
    }

    private func actions(@ViewBuilder _ buttons: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8, content: buttons).labelStyle(ActionLabelStyle(showsTitle: true))
            HStack(spacing: 8, content: buttons).labelStyle(ActionLabelStyle(showsTitle: false))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.canvas)
        .overlay(alignment: .top) { Hairline() }
    }

    @ViewBuilder
    private func buttons(_ quote: Quote) -> some View {
        sendButtons(SharedQuote(quote))
        Button { isEditing = true } label: { Label("Edit", systemImage: "pencil") }
            .buttonStyle(PrimerButtonStyle(fillsWidth: true))
        Button { isConfirming = true } label: { Label("Delete", systemImage: "trash") }
            .buttonStyle(PrimerButtonStyle(.danger, fillsWidth: true))
    }

    @ViewBuilder
    private func buttons(_ new: CatalogQuote) -> some View {
        sendButtons(SharedQuote(new))
        Button { attempt("This quote could not be added.") { try add(new) } } label: { Label("Add to library", systemImage: "plus") }
            .buttonStyle(PrimerButtonStyle(.primary, fillsWidth: true))
            .accessibilityIdentifier("add-new-quote")
    }

    @ViewBuilder
    private func sendButtons(_ quote: SharedQuote) -> some View {
        Button {
            Clipboard.system.copy(quote.draft.shareText) {
                copies += 1
                AccessibilityNotification.Announcement("Copied").post()
            }
        } label: {
            Label(justCopied ? "Copied" : "Copy", systemImage: justCopied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(PrimerButtonStyle(fillsWidth: true))
        .task(id: copies) {
            guard copies > 0 else { return }
            justCopied = true
            try? await Task.sleep(for: .message(.seconds(2.5)))
            if !Task.isCancelled { justCopied = false }
        }
        Button { share(quote) } label: { Label("Share", systemImage: "square.and.arrow.up") }
            .buttonStyle(PrimerButtonStyle(fillsWidth: true))
    }
}

/// Icon over a small title, so four actions fit side by side. Large text drops the titles.
private struct ActionLabelStyle: LabelStyle {
    @ScaledMetric private var iconHeight = 18
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon.frame(height: iconHeight)
            if showsTitle { configuration.title.font(.geist(12, .medium)).lineLimit(1) }
        }
    }
}
