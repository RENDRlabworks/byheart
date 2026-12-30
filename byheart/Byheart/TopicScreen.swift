import ByheartCore
import ByheartKit
import SwiftUI

/// Which kinds of new quotes the reader likes to receive.
struct TopicScreen: View {
    @Environment(\.byheartPalette) private var palette
    let catalog: Catalog
    let changed: () -> Void

    @AppStorage(DailyQuote.topicsKey, store: ByheartTheme.defaults) private var picks = TopicPicks()

    var body: some View {
        let counts = counts
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Pick the kinds of quotes you like to receive. With none picked, you get some of everything.")
                    .font(.geist(15))
                    .lineSpacing(3)
                VStack(spacing: 0) {
                    ForEach(catalog.topics) { topic in
                        row(topic, count: counts[topic.id, default: 0])
                            .overlay(alignment: .top) {
                                if topic != catalog.topics.first { Hairline() }
                            }
                    }
                }
                .primerBox()
                Text("Every quote was checked against the text of a book that is out of copyright. The ones you add get their topics as tags.")
                    .font(.geist(13))
                    .lineSpacing(2)
                    .foregroundStyle(palette.textMuted)
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Topics")
        .sensoryFeedback(.selection, trigger: picks)
        .onChange(of: picks) { changed() }
    }

    private var counts: [String: Int] {
        Dictionary(catalog.quotes.flatMap(\.topics).map { ($0, 1) }, uniquingKeysWith: +)
    }

    private func row(_ topic: Catalog.Topic, count: Int) -> some View {
        let isPicked = picks.ids.contains(topic.id)
        return Button {
            picks.ids.formSymmetricDifference([topic.id])
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isPicked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundStyle(isPicked ? palette.tint : palette.textMuted)
                    .accessibilityHidden(true)
                Text(topic.name).font(.geist(15, .medium))
                Spacer(minLength: 8)
                Text("\(count)").font(.geist(14)).monospacedDigit().foregroundStyle(palette.textMuted)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .buttonStyle(.row)
        .accessibilityLabel("\(topic.name), \(count) quotes")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("topic-\(topic.id)")
    }
}
