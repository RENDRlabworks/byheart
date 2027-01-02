import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI

/// What is typed and which tags are picked. Kept apart from the list so a keystroke only
/// redraws the views that read it.
@Observable
final class Browsing {
    var typed = ""
    var tags: Set<UUID> = []
    var onlyFavorites = false

    func clear() {
        typed = ""
        tags = []
        onlyFavorites = false
    }
}

/// What can be done to a quote without opening it.
enum QuoteAction { case copy, share, favorite, edit, delete }

struct QuoteListScreen: View {
    let browsing: Browsing
    let today: UUID?
    /// Today's quote, when it comes from the collection.
    let new: CatalogQuote?
    let unfinished: UnfinishedNotice?
    let act: (QuoteAction, Quote) -> Void
    let actOnNew: (NewQuoteAction, CatalogQuote) -> Void
    let add: () -> Void
    let export: () -> Void
    let changed: () -> Void
    let reload: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(QuoteOrder.key, store: ByheartTheme.defaults) private var order: QuoteOrder = .newest
    @AppStorage(DailyQuote.isShownKey, store: ByheartTheme.defaults) private var showsDaily = true
    @AppStorage(BackupReminder.lastExportKey, store: ByheartTheme.defaults) private var lastExport = 0.0
    @AppStorage(BackupReminder.lastChangeKey, store: ByheartTheme.defaults) private var lastChange = 0.0
    @AppStorage(BackupReminder.snoozedKey, store: ByheartTheme.defaults) private var snoozed = 0.0
    @Query(Library.newestFirst) private var quotes: [Quote]
    @Query(sort: \Tag.name) private var tags: [Tag]

    var body: some View {
        let counts = Library.tagCounts(in: quotes)
        QuoteBrowser(
            browsing: browsing,
            order: $order,
            entries: order.sorted(quotes.map(QuoteEntry.init), author: \.author),
            tags: tags.map { TagEntry($0, count: counts[$0.uuid, default: 0]) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) },
            today: showsDaily ? today : nil,
            new: showsDaily ? new : nil,
            unfinished: unfinished,
            backup: isBackupDue ? BackupNotice(lastExport: Date(stamp: lastExport), export: export) { snoozed = Date.now.timeIntervalSince1970 } : nil,
            act: { action, id in
                if let quote = quotes.first(where: { $0.uuid == id }) { act(action, quote) }
            },
            actOnNew: { action in
                if let new { actOnNew(action, new) }
            },
            add: add
        )
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, Library(context).isBehind(showing: quotes.count) { reload() }
        }
        .onChange(of: tags.map(\.uuid), initial: true) {
            try? Library(context).mergeRepeatedTags()
        }
        .onChange(of: quotes.map(\.uuid)) { changed() }
    }

    private var isBackupDue: Bool {
        !LibraryStorage.syncs && BackupReminder.isDue(
            quotes: quotes.count, newest: quotes.first?.dateAdded, lastChange: Date(stamp: lastChange),
            lastExport: Date(stamp: lastExport), snoozed: Date(stamp: snoozed)
        )
    }
}

struct TagEntry: Identifiable, Equatable {
    let id: UUID
    let name: String
    let hex: String
    let count: Int

    init(_ tag: Tag, count: Int = 0) {
        id = tag.uuid
        name = tag.name
        hex = tag.colorHex
        self.count = count
    }
}

/// One row's worth of a quote, read from the store once instead of on every keystroke.
struct QuoteEntry: Identifiable {
    let id: PersistentIdentifier
    let uuid: UUID
    let text: String
    let author: String
    let source: String
    let page: String
    let note: String
    let isFavorite: Bool
    let tags: [TagEntry]
    let search: SearchText

    var credit: String { [author, source].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ") }

    init(_ quote: Quote) {
        id = quote.persistentModelID
        uuid = quote.uuid
        text = TextFold.singleLine(quote.text)
        author = quote.author
        source = quote.source
        page = quote.page
        note = quote.note
        isFavorite = quote.isFavorite
        tags = quote.sortedTags.map { TagEntry($0) }
        search = SearchText(text: quote.text, author: author, source: source, page: page, note: note, tags: tags.map(\.name))
    }
}

private struct QuoteBrowser: View {
    @Environment(\.byheartPalette) private var palette
    @Bindable var browsing: Browsing
    @Binding var order: QuoteOrder
    let entries: [QuoteEntry]
    let tags: [TagEntry]
    let today: UUID?
    let new: CatalogQuote?
    let unfinished: UnfinishedNotice?
    let backup: BackupNotice?
    let act: (QuoteAction, UUID) -> Void
    let actOnNew: (NewQuoteAction) -> Void
    let add: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isSearching: Bool

    /// With fewer quotes than this, one from the library only repeats what is right below it.
    private static let enoughForDaily = 3

    var body: some View {
        let query = SearchQuery(browsing.typed)
        // A picked tag may since have been deleted or merged away.
        let picked = browsing.tags.intersection(tags.map(\.id))
        let hasFavorites = entries.contains(where: \.isFavorite)
        let onlyFavorites = browsing.onlyFavorites && hasFavorites
        let isFiltered = !query.isEmpty || !picked.isEmpty || onlyFavorites
        let results = entries.filter { entry in
            (entry.isFavorite || !onlyFavorites) && picked.isSubset(of: entry.tags.map(\.id)) && query.matches(entry.search)
        }
        let hasChips = hasFavorites || !tags.isEmpty

        VStack(spacing: 0) {
            if !entries.isEmpty {
                SearchBox(typed: $browsing.typed, isFocused: $isSearching)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, hasChips ? 4 : 12)
                if hasChips { chips(picked, favorites: hasFavorites ? onlyFavorites : nil) }
                Hairline()
            }
            ScrollView {
                Group {
                    if entries.isEmpty {
                        VStack(spacing: 16) {
                            unfinished
                            dailyCard
                            welcome
                        }
                    } else {
                        library(results, query: query, isFiltered: isFiltered)
                    }
                }
                .padding(16)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: results.map(\.id))
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @ViewBuilder
    private var dailyCard: some View {
        let saved = entries.first { $0.uuid == today }
        if let entry = saved.map(DailyEntry.init) ?? new.map(DailyEntry.init), new != nil || entries.count >= Self.enoughForDaily {
            DailyCard(entry: entry, act: { act($0, entry.uuid) }, actOnNew: actOnNew).transition(fadeIn)
        }
    }

    private func library(_ results: [QuoteEntry], query: SearchQuery, isFiltered: Bool) -> some View {
        VStack(spacing: 16) {
            if !isFiltered {
                // One at a time. The export can wait until this quote is in it.
                if let unfinished { unfinished } else { backup }
                dailyCard
            }
            VStack(spacing: 0) {
                header(showing: results.count, isFiltered: isFiltered)
                if results.isEmpty {
                    noMatches.transition(fadeIn)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { entry in
                            QuoteRow(entry: entry, query: query) { act($0, entry.uuid) }.geometryGroup().transition(fadeIn)
                        }
                    }
                }
            }
            .primerBox()
        }
    }

    /// Rows that no longer match go at once, so text never fades out underneath other text.
    private var fadeIn: AnyTransition { .asymmetric(insertion: .opacity, removal: .identity) }

    /// `favorites` is nil while nothing is a favorite, and there is nothing to filter by.
    private func chips(_ picked: Set<UUID>, favorites: Bool?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if let favorites {
                    Button { browsing.onlyFavorites = !favorites } label: { FavoritesChip(isPicked: favorites) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Favorites")
                        .accessibilityHint("Filters the list")
                        .accessibilityAddTraits(favorites ? .isSelected : [])
                        .accessibilityIdentifier("chip-favorites")
                }
                ForEach(tags) { tag in
                    let isPicked = picked.contains(tag.id)
                    Button {
                        browsing.tags = picked.symmetricDifference([tag.id])
                    } label: {
                        TagChip(tag: tag, isPicked: isPicked)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(tag.name), \(tag.count)")
                    .accessibilityHint("Filters the list")
                    .accessibilityAddTraits(isPicked ? .isSelected : [])
                    .accessibilityIdentifier("chip-\(tag.name)")
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 4)
    }

    private func header(showing count: Int, isFiltered: Bool) -> some View {
        HStack(spacing: 16) {
            Text(isFiltered ? "\(count) of \(entries.count) quotes" : entries.count == 1 ? "1 quote" : "\(entries.count) quotes")
                .font(.geist(13, .semibold))
                .monospacedDigit()
                .accessibilityIdentifier("count")
            Spacer(minLength: 0)
            if isFiltered {
                Button {
                    browsing.clear()
                    // The search is over, and the keyboard would cover the quotes that come back.
                    isSearching = false
                } label: {
                    Text("Clear").font(.geist(13, .medium)).foregroundStyle(palette.tint).frame(minHeight: 40).contentShape(Rectangle())
                }
            }
            Menu {
                Picker("Sort by", selection: $order) {
                    ForEach(QuoteOrder.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(order.title)
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .font(.geist(13, .medium))
                .foregroundStyle(palette.textMuted)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Sort by, \(order.title)")
            .accessibilityIdentifier("sort")
        }
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(palette.header)
    }

    private var noMatches: some View {
        VStack(spacing: 4) {
            Text("No quotes match").font(.geist(16, .semibold))
            Text("Try fewer words or clear the filters.").font(.geist(14)).foregroundStyle(palette.textMuted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 40)
        .overlay(alignment: .top) { Hairline() }
    }

    private var welcome: some View {
        VStack(spacing: 8) {
            Text("Save your first quote").font(.geist(20, .semibold))
            Text("Type one in, or select text in Safari or Books, tap Share and pick Byheart.")
                .font(.geist(15))
                .lineSpacing(3)
                .foregroundStyle(palette.textMuted)
            Button("Add quote", action: add).buttonStyle(PrimerButtonStyle(.primary)).padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 40)
        .primerBox()
    }
}

private struct SearchBox: View {
    @Environment(\.byheartPalette) private var palette
    @Binding var typed: String
    let isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.textMuted).accessibilityHidden(true).allowsHitTesting(false)
            TextField("Search quotes", text: $typed, prompt: Text("Search words, authors, notes, tags").foregroundStyle(palette.textMuted))
                .focused(isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("search-input")
            if !typed.isEmpty {
                Button { typed = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(palette.textMuted).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-12)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.geist(15))
        .primerField(isFocused: isFocused.wrappedValue) { isFocused.wrappedValue = true }
    }
}

/// Outlined with a colour dot until picked, then filled like the label itself.
private struct TagChip: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    let tag: TagEntry
    let isPicked: Bool

    var body: some View {
        let color = RGB(hex: tag.hex) ?? RGB(hex: "cfd3d7")!
        let style = LabelColors(color, dark: scheme == .dark)
        HStack(spacing: 6) {
            if !isPicked { Circle().fill(Color(color)).frame(width: 8, height: 8) }
            Text(tag.name).lineLimit(1)
            if isPicked { Image(systemName: "xmark").imageScale(.small) }
        }
        .chip(
            ink: isPicked ? Color(style.foreground) : palette.text,
            fill: isPicked ? Color(style.background).opacity(style.backgroundOpacity) : .clear,
            border: isPicked ? Color(style.border).opacity(style.borderOpacity) : palette.border
        )
    }
}

private struct FavoritesChip: View {
    @Environment(\.byheartPalette) private var palette
    let isPicked: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "star.fill").imageScale(.small).foregroundStyle(isPicked ? palette.onPrimary : palette.tint)
            Text("Favorites").lineLimit(1)
            if isPicked { Image(systemName: "xmark").imageScale(.small) }
        }
        .chip(
            ink: isPicked ? palette.onPrimary : palette.text,
            fill: isPicked ? palette.primary : .clear,
            border: isPicked ? .clear : palette.border
        )
    }
}

private extension View {
    func chip(ink: Color, fill: Color, border: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: Primer.radius, style: .circular)
        return font(.geist(13, .medium))
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(border, lineWidth: 1) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

struct BackupNotice: View {
    let lastExport: Date?
    let export: () -> Void
    let later: () -> Void

    var body: some View {
        Notice(.attention, symbol: "square.and.arrow.up") {
            Text("Back up your quotes").font(.geist(14, .semibold))
            if let lastExport {
                Text("Your last export was on \(lastExport, format: .dateTime.day().month(.wide)). What you changed since then is only on this iPhone.")
            } else {
                Text("They are only on this iPhone. Deleting the app deletes them.")
            }
            FlowLayout(spacing: 8) {
                Button("Export", action: export).buttonStyle(PrimerButtonStyle())
                Button("Not now", action: later).buttonStyle(PrimerButtonStyle())
            }
        }
    }
}

/// For a quote that was left in the share sheet before it was saved.
struct UnfinishedNotice: View {
    @Environment(\.byheartPalette) private var palette
    let quote: UnfinishedQuote
    let resume: () -> Void
    let discard: () -> Void

    var body: some View {
        let words = TextFold.singleLine(quote.draft.text)
        Notice(.plain, symbol: "clock.arrow.circlepath") {
            Text("You have an unfinished quote from another app").font(.geist(14, .semibold))
            if !words.isEmpty { Text(words).lineLimit(2).foregroundStyle(palette.textMuted) }
            FlowLayout(spacing: 8) {
                Button("Continue", action: resume).buttonStyle(PrimerButtonStyle())
                Button("Discard", action: discard).buttonStyle(PrimerButtonStyle())
            }
        }
    }
}

private struct QuoteRow: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: QuoteEntry
    let query: SearchQuery
    let act: (QuoteAction) -> Void

    var body: some View {
        NavigationLink(value: Route.quote(entry.uuid)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(query.highlighted(query.excerpt(of: entry.text, visible: typeSize.isAccessibilitySize ? 24 : 70), palette: palette))
                        .font(.geist(15))
                        .lineSpacing(3)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if entry.isFavorite {
                        Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(palette.tint).accessibilityLabel("Favorite")
                    }
                }
                if !entry.author.isEmpty || !entry.source.isEmpty {
                    Text(credit).font(.geist(13)).foregroundStyle(palette.textMuted).lineLimit(2)
                }
                if let reason {
                    Text(reason).font(.geist(13)).foregroundStyle(palette.textMuted).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
                if !entry.tags.isEmpty {
                    FlowLayout {
                        ForEach(entry.tags) { TagLabel($0.name, hex: $0.hex, query: query) }
                    }
                    .padding(.top, 2)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("quote-row")
        // Filled, so the row keeps its colour when it lifts off the page.
        .background(palette.surface)
        .contextMenu { QuoteMenu(entry: entry, act: act) }
        .overlay(alignment: .top) { Hairline() }
    }

    private var credit: AttributedString {
        joined([entry.author, entry.source].filter { !$0.isEmpty }.map { query.highlighted($0, palette: palette) })
    }

    /// Why the quote was found, when nothing else in its row shows it. Without a search there is no reason to give.
    private var reason: AttributedString? {
        let (page, note) = query.hidden(in: entry.search)
        var parts: [AttributedString] = []
        if !page.isEmpty {
            parts.append(AttributedString(entry.page.first?.isNumber == true ? "Page " : "") + query.highlighted(entry.page, palette: palette))
        }
        if !note.isEmpty {
            let excerpt = note.excerpt(of: TextFold.singleLine(entry.note), visible: typeSize.isAccessibilitySize ? 24 : 30, limit: 120)
            parts.append(AttributedString("Note: ") + query.highlighted(excerpt, palette: palette))
        }
        return parts.isEmpty ? nil : joined(parts)
    }

    private func joined(_ parts: [AttributedString]) -> AttributedString {
        parts.dropFirst().reduce(parts[0]) { $0 + AttributedString(" \u{00B7} ") + $1 }
    }
}

extension QuoteOrder {
    var title: String {
        switch self {
        case .newest: "Newest"
        case .oldest: "Oldest"
        case .author: "Author"
        }
    }
}

/// What pressing and holding a quote offers.
struct QuoteMenu: View {
    let entry: QuoteEntry
    let act: (QuoteAction) -> Void

    var body: some View {
        Button { act(.copy) } label: { Label("Copy", systemImage: "doc.on.doc") }
        Button { act(.share) } label: { Label("Share", systemImage: "square.and.arrow.up") }
        Button { act(.favorite) } label: {
            Label(entry.isFavorite ? "Remove favorite" : "Favorite", systemImage: entry.isFavorite ? "star.slash" : "star")
        }
        Button { act(.edit) } label: { Label("Edit", systemImage: "pencil") }
        Divider()
        Button(role: .destructive) { act(.delete) } label: { Label("Delete", systemImage: "trash") }
    }
}
