import ByheartCore
import SwiftUI
import UIKit
import WidgetKit

/// Where the widget is, and how much room it has there.
public enum WidgetShape: CaseIterable, Sendable {
    /// On the Home Screen. Small and medium look like the card in the library, large like a picture of the quote.
    case small, medium, large
    /// On the Lock Screen, in a few lines or in one.
    case underClock, aboveClock

    public init(_ family: WidgetFamily) {
        self = switch family {
        case .systemMedium: .medium
        case .systemLarge: .large
        case .accessoryRectangular: .underClock
        case .accessoryInline: .aboveClock
        default: .small
        }
    }

    /// The ribbon at the bottom of a large widget, as a share of the height, and the part of it that words stay clear of.
    static let ribbon: CGFloat = 0.42, clear: CGFloat = 0.39
}

public extension DailyPage {
    /// What the list of widgets shows before the app has been opened.
    static let sample = DailyPage(id: UUID(), text: "Our life is frittered away by detail.", author: "Henry David Thoreau", source: "Walden")
    internal static let missing = DailyPage(id: UUID(), text: "Open Byheart for your first quote.")
}

/// The words of a widget. What is behind them is separate, because iOS takes it away on the Lock Screen,
/// in StandBy and on a tinted Home Screen.
public struct DailyWidgetView: View {
    @Environment(\.byheartPalette) private var palette
    private let page: DailyPage
    private let shape: WidgetShape
    private let margins: EdgeInsets

    public init(_ page: DailyPage?, _ shape: WidgetShape, margins: EdgeInsets) {
        self.page = page ?? .missing
        self.shape = shape
        self.margins = margins
    }

    public var body: some View {
        if shape == .aboveClock {
            oneLine
        } else {
            GeometryReader { frame in
                content(in: frame.size)
                    .frame(width: frame.size.width, height: frame.size.height, alignment: shape == .underClock ? .leading : .topLeading)
                    .background(alignment: .bottom) {
                        if shape == .large { WidgetRibbon(width: frame.size.width, height: frame.size.height * WidgetShape.ribbon) }
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(["Quote of the day", page.text, page.author, page.source].filter { !$0.isEmpty }.joined(separator: ", "))
        }
    }

    /// The whole quote if it is short enough, or else who said it.
    private var oneLine: some View {
        ViewThatFits {
            Label(TextFold.singleLine(page.text), systemImage: "quote.opening")
            if !page.author.isEmpty { Label("Quote by \(page.author)", systemImage: "quote.opening") }
            Label("Quote of the day", systemImage: "quote.opening")
        }
    }

    private func content(in size: CGSize) -> some View {
        let words = WidgetWords(page, shape, in: CGSize(
            width: size.width - margins.leading - margins.trailing,
            height: size.height - margins.top - (shape == .large ? size.height * WidgetShape.clear : margins.bottom)
        ))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(words.quote.lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.custom(words.quote.fontName(ofLine: index), fixedSize: words.quote.size))
                    .tracking(words.quote.tracking)
                    .fixedSize()
                    .frame(height: words.step)
            }
            // In the corner of the smaller ones, and right below the quote in the others.
            if shape == .small || shape == .medium { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 0) {
                if !words.author.isEmpty {
                    credit(words.author, shape == .large ? .regular : .semibold, size: WidgetWords.authorSize(shape))
                }
                if !words.source.isEmpty {
                    credit(words.source, .regular, size: WidgetWords.sourceSize)
                        .foregroundStyle(shape == .large ? palette.source : palette.text)
                }
            }
            .padding(.top, WidgetWords.gap(shape))
            .widgetAccentable()
        }
        .foregroundStyle(shape == .underClock ? AnyShapeStyle(.primary) : AnyShapeStyle(palette.text))
        .padding(.leading, margins.leading)
        .padding(.trailing, margins.trailing)
        .padding(.top, margins.top)
        .padding(.bottom, margins.bottom)
    }

    private func credit(_ text: String, _ face: Geist, size: CGFloat) -> some View {
        Text(text)
            .font(.custom(face.rawValue, fixedSize: size))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(height: WidgetWords.height(ofCredit: size))
    }
}

/// What is behind the words: the theme's background, with the squares of the daily card in the smaller ones.
public struct DailyWidgetBackground: View {
    @Environment(\.byheartPalette) private var palette
    private let page: DailyPage
    private let shape: WidgetShape
    private let margins: EdgeInsets

    public init(_ page: DailyPage?, _ shape: WidgetShape, margins: EdgeInsets) {
        self.page = page ?? .missing
        self.shape = shape
        self.margins = margins
    }

    public var body: some View {
        ZStack {
            palette.canvas
            if shape == .small || shape == .medium {
                palette.header
                GeometryReader { frame in
                    DotGrid(color: palette.primary, size: frame.size, margin: 1) {
                        Halftone.squares(
                            width: frame.size.width, height: frame.size.height, time: 0, seed: Halftone.seed(for: page.id),
                            wordsEnd: margins.leading + WidgetWords.creditWidth(page, shape), $0
                        )
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The theme's ribbon. Each of its colours is a picture of its own, so that iOS can give them two shades on a tinted Home Screen.
private struct WidgetRibbon: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.displayScale) private var scale
    let width, height: CGFloat

    var body: some View {
        let dots = palette.art.dots(width: width, height: height, pitch: 4)
        ZStack {
            picture(dots.filter { !$0.isAccent }).foregroundStyle(palette.primary).widgetAccentable()
            picture(dots.filter(\.isAccent)).foregroundStyle(palette.ribbon)
        }
        .frame(width: width, height: height)
    }

    private func picture(_ dots: [ThemeArt.Dot]) -> Image {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { renderer in
            for dot in dots {
                renderer.cgContext.fillEllipse(in: CGRect(x: dot.x - dot.radius, y: dot.y - dot.radius, width: 2 * dot.radius, height: 2 * dot.radius))
            }
        }
        return Image(uiImage: picture).renderingMode(.template)
    }
}

/// Which words a widget shows, and how large they are: as large as the room allows, without breaking a word in two.
@MainActor
struct WidgetWords {
    let quote: PictureText
    /// From one line of the quote to the next.
    let step: CGFloat
    /// Empty when there is none, or no room for it.
    let author, source: String

    static let sourceSize: CGFloat = 13
    static func authorSize(_ shape: WidgetShape) -> CGFloat { shape == .small || shape == .underClock ? 12 : 14 }
    static func height(ofCredit size: CGFloat) -> CGFloat { (size * 1.3).rounded() }
    /// Between the quote and the author.
    static func gap(_ shape: WidgetShape) -> CGFloat { shape == .underClock ? 0 : shape == .large ? 10 : 7 }

    /// `room` is what is left inside the margins, and above the ribbon.
    init(_ page: DailyPage, _ shape: WidgetShape, in room: CGSize) {
        var author = page.author
        let source = shape == .medium || shape == .large ? page.source : ""
        let credits = (author.isEmpty ? 0 : Self.height(ofCredit: Self.authorSize(shape))) + (source.isEmpty ? 0 : Self.height(ofCredit: Self.sourceSize))
        let small = CGSize(width: room.width, height: room.height - (credits > 0 ? credits + Self.gap(shape) : 0))
        var quote = Self.fitting(page.text, shape, in: small)
        // The Lock Screen has only four or five lines. The author goes when that saves the end of the quote.
        if shape == .underClock, quote.isCut, case let alone = Self.fitting(page.text, shape, in: room), !alone.isCut {
            quote = alone
            author = ""
        }
        self.quote = quote
        self.author = author
        self.source = source
        step = Self.step(shape, quote.size)
    }

    /// How far the author and source reach.
    static func creditWidth(_ page: DailyPage, _ shape: WidgetShape) -> CGFloat {
        max(
            PictureText.width(of: page.author, .medium, size: authorSize(shape)),
            shape == .medium ? PictureText.width(of: page.source, .geist, size: sourceSize) : 0
        )
    }

    private static func step(_ shape: WidgetShape, _ size: CGFloat) -> CGFloat {
        switch shape {
        case .large: PictureText.step(size)
        case .underClock: size * 1.16
        default: size * 1.24
        }
    }

    private static func sizes(_ shape: WidgetShape) -> ClosedRange<CGFloat> {
        switch shape {
        case .small: 11...20
        case .medium: 12...21
        case .large: 13...32
        case .underClock, .aboveClock: 12...15
        }
    }

    private static func fitting(_ text: String, _ shape: WidgetShape, in room: CGSize) -> PictureText {
        let face: PictureText.Face = shape == .large ? .fraunces : .medium, sizes = sizes(shape)
        // Only the large one has room for the lines of a poem.
        let text = shape == .large ? text.trimmingCharacters(in: .whitespacesAndNewlines) : TextFold.singleLine(text)
        let isPoem = text.contains(where: \.isNewline), words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var size = sizes.upperBound
        if isPoem { size = min(size, max(sizes.lowerBound, PictureWords.largestSize(for: text, isPoem: true, width: room.width))) }
        func most() -> Int { max(1, Int(room.height / step(shape, size))) }
        func fits() -> Bool {
            words.allSatisfy { PictureText.width(of: $0, face, size: size) <= room.width }
                && PictureText.lines(of: text, face, size: size, width: room.width).count <= most()
        }
        while size > sizes.lowerBound, !fits() { size -= 1 }
        return PictureText(text, face, size: size, width: room.width, most: most(), isBalanced: shape == .large && !isPoem)
    }
}
