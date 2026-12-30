import ByheartCore
import ByheartKit
import SwiftUI

/// The quote of the day as a small poster in the theme's own colours.
struct DailyCard: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: QuoteEntry
    @State private var creditSize = CGSize.zero

    var body: some View {
        NavigationLink(value: Route.quote(entry.uuid)) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quote of the day").font(.geist(13, .semibold))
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
                .onGeometryChange(for: CGSize.self) { $0.size } action: { creditSize = $0 }
                .padding(.trailing, 72)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .bottomLeading)
                .padding(.top, 52)
                .padding([.horizontal, .bottom], 16)
                // Only down here, so the dots never run into the quote.
                .background { DriftingHalftone(color: palette.art, seed: Halftone.seed(for: entry.uuid), creditSize: creditSize) }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(palette.onPrimary)
            .background(palette.primary)
            .clipShape(RoundedRectangle(cornerRadius: Primer.radius, style: .circular))
            .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityIdentifier("daily-quote")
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
    let creditSize: CGSize

    @State private var start = Date.now
    @State private var isOnScreen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion || !isOnScreen || scenePhase != .active)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(start) / 2
            Canvas { context, size in
                let words = CGRect(origin: CGPoint(x: 16, y: size.height - 16 - creditSize.height), size: creditSize)
                var dots = Path()
                for x in stride(from: Halftone.step / 2, to: size.width + Halftone.step, by: Halftone.step) {
                    // From the bottom up, so the last row always sits the same way on the edge.
                    for up in stride(from: Halftone.step / 2, to: size.height, by: Halftone.step) {
                        let y = size.height - up
                        guard let radius = Halftone.radius(
                            x: x, y: y, width: size.width, height: size.height, time: time, seed: seed, words: words
                        ) else { continue }
                        dots.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    }
                }
                context.fill(dots, with: .color(color))
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
        .accessibilityHidden(true)
    }
}
