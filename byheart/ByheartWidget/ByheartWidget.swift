import ByheartCore
import ByheartKit
import SwiftUI
import WidgetKit

@main
struct DailyQuoteWidget: Widget {
    init() { Geist.register() }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DailyQuote.widgetKind, provider: DailyProvider()) { DailyContent(turn: $0) }
            .configurationDisplayName("Quote of the day")
            .description("A new quote every day, in the colors of your theme.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
            // The ribbon and the squares reach the edges. The words keep the margins.
            .contentMarginsDisabled()
    }
}

/// One quote, from its midnight to the next.
struct DailyTurn: TimelineEntry {
    let date: Date
    /// Nil until the app has been opened.
    let page: DailyPage?
    let theme: ByheartTheme
}

struct DailyProvider: TimelineProvider {
    /// iOS asks again after the last one. The app also has the widget drawn again when something changes.
    private static let days = 3

    func placeholder(in context: Context) -> DailyTurn {
        DailyTurn(date: .now, page: .sample, theme: .system)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (DailyTurn) -> Void) {
        let isPreview = context.isPreview
        Task { @MainActor in
            let turn = Self.turns(count: 1)[0]
            completion(isPreview && turn.page == nil ? DailyTurn(date: turn.date, page: .sample, theme: turn.theme) : turn)
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<DailyTurn>) -> Void) {
        Task { @MainActor in
            completion(Timeline(entries: Self.turns(count: Self.days), policy: .atEnd))
        }
    }

    @MainActor
    private static func turns(count: Int) -> [DailyTurn] {
        let pages = DailyPages.saved() ?? DailyPages(firstDay: 0, pages: []), theme = ByheartTheme.saved
        return pages.turns(from: .now, count: count).map { DailyTurn(date: $0.date, page: $0.page, theme: theme) }
    }
}

private struct DailyContent: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetContentMargins) private var margins
    let turn: DailyTurn

    var body: some View {
        let shape = WidgetShape(family), palette = turn.theme.palette
        DailyWidgetView(turn.page, shape, margins: margins)
            .environment(\.byheartPalette, palette)
            .containerBackground(for: .widget) {
                // iOS draws this apart from the words, so the theme given to them does not reach it.
                DailyWidgetBackground(turn.page, shape, margins: margins).environment(\.byheartPalette, palette)
            }
            .widgetURL(turn.page?.link)
    }
}
