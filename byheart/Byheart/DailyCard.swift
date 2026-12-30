import ByheartCore
import ByheartKit
import SwiftUI

/// The quote of the day, from the library or new to the reader.
struct DailyEntry {
    let uuid: UUID
    let text: String
    let author: String
    let source: String
    let shareText: String
    /// Nil while the quote is not in the library.
    let saved: QuoteEntry?

    init(_ saved: QuoteEntry) {
        uuid = saved.uuid
        text = saved.text
        author = saved.author
        source = saved.source
        shareText = saved.shareText
        self.saved = saved
    }

    init(_ new: CatalogQuote) {
        uuid = new.id
        text = TextFold.singleLine(new.text)
        author = new.author
        source = new.source
        shareText = new.shareText
        saved = nil
    }
}

/// What can be done with a quote that is not in the library yet.
enum NewQuoteAction { case add, another, copy, topics }

/// The quote of the day, in the colour of the list's header with the theme's main colour drifting behind it.
struct DailyCard: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: DailyEntry
    let act: (QuoteAction) -> Void
    let actOnNew: (NewQuoteAction) -> Void
    @State private var creditWidth: CGFloat = 0

    private struct Mark: Equatable {
        let uuid: UUID
        let isSaved: Bool
        let isFavorite: Bool
    }

    var body: some View {
        NavigationLink(value: Route.quote(entry.uuid)) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quote of the day").font(.geist(13, .semibold)).padding(.trailing, entry.saved == nil ? 76 : 32)
                    Text(entry.text)
                        .font(.geist(entry.text.count > 140 ? 18 : 22, .medium))
                        .lineSpacing(4)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 7)
                }
                .padding([.horizontal, .top], 16)
                VStack(alignment: .leading, spacing: 3) {
                    if !entry.author.isEmpty { Text(entry.author).font(.geist(14, .semibold)) }
                    if !entry.source.isEmpty { Text(entry.source).font(.geist(13)) }
                }
                .lineLimit(2)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { creditWidth = $0 }
                .padding(.trailing, 72)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .bottomLeading)
                .padding(.top, 52)
                .padding([.horizontal, .bottom], 16)
            }
            .contentTransition(.opacity)
            .multilineTextAlignment(.leading)
            .foregroundStyle(palette.text)
            .background { DriftingHalftone(color: palette.primary, seed: Halftone.seed(for: entry.uuid), wordsEnd: 16 + creditWidth) }
            .background(palette.header)
            .primerBox()
            .contentShape(Rectangle())
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Primer.radius, style: .circular))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityIdentifier("daily-quote")
        .contextMenu { menu }
        // On top of the link and not inside it, so the buttons can be tapped by themselves.
        .overlay(alignment: .topTrailing) { corner }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: entry.uuid)
        .sensoryFeedback(trigger: Mark(uuid: entry.uuid, isSaved: entry.saved != nil, isFavorite: entry.saved?.isFavorite ?? false)) { old, new in
            guard old.uuid == new.uuid else { return nil }
            return new.isSaved && !old.isSaved ? .success : .selection
        }
    }

    @ViewBuilder
    private var menu: some View {
        if let saved = entry.saved {
            QuoteMenu(entry: saved, act: act)
        } else {
            Button { actOnNew(.add) } label: { Label("Add to library", systemImage: "plus") }
            Button { actOnNew(.copy) } label: { Label("Copy", systemImage: "doc.on.doc") }
            ShareLink(item: entry.shareText) { Label("Share", systemImage: "square.and.arrow.up") }
            Divider()
            Button { actOnNew(.another) } label: { Label("Show another", systemImage: "arrow.clockwise") }
            Button { actOnNew(.topics) } label: { Label("Choose topics", systemImage: "checklist") }
        }
    }

    private var corner: some View {
        HStack(spacing: 0) {
            if let saved = entry.saved {
                button(saved.isFavorite ? "Remove favorite" : "Favorite", saved.isFavorite ? "star.fill" : "star") { act(.favorite) }
                    .accessibilityIdentifier("daily-favorite")
            } else {
                button("Show another", "arrow.clockwise") { actOnNew(.another) }.accessibilityIdentifier("daily-another")
                button("Add to library", "plus") { actOnNew(.add) }.accessibilityIdentifier("daily-add")
            }
        }
        .padding(.top, 2)
        .padding(.trailing, 4)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: 18, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(palette.tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
    }
}

private struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}

private struct DriftingHalftone: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let color: Color
    let seed: Double
    let wordsEnd: CGFloat

    @State private var start = Date.now
    @State private var isOnScreen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduceMotion || !isOnScreen || scenePhase != .active)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(start) / 2
            Canvas { context, size in
                // One path for each shade, because thousands of separate fills are slow.
                var shades = Array(repeating: Path(), count: 12)
                Halftone.squares(width: size.width, height: size.height, time: time, seed: seed, wordsEnd: wordsEnd) { x, y, strength in
                    let shade = Int((strength / Halftone.strongest * Double(shades.count)).rounded(.up))
                    shades[min(shades.count, max(1, shade)) - 1].addDot(x: x, y: y)
                }
                for (index, path) in shades.enumerated() {
                    context.fill(path, with: .color(color.opacity(Halftone.strongest * Double(index + 1) / Double(shades.count))))
                }
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
        .accessibilityHidden(true)
    }
}
