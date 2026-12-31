import ByheartCore
import SwiftUI
import XCTest
@testable import ByheartKit

@MainActor
final class WidgetWordsTests: XCTestCase {
    /// The room for words on the smallest iPhone, on one in the middle and on the largest.
    private let phones: [[WidgetShape: CGSize]] = [
        [.small: CGSize(width: 148, height: 148), .medium: CGSize(width: 321, height: 148), .large: CGSize(width: 321, height: 324), .underClock: CGSize(width: 153, height: 68)],
        [.small: CGSize(width: 158, height: 158), .medium: CGSize(width: 338, height: 158), .large: CGSize(width: 338, height: 354), .underClock: CGSize(width: 160, height: 72)],
        [.small: CGSize(width: 170, height: 170), .medium: CGSize(width: 364, height: 170), .large: CGSize(width: 364, height: 382), .underClock: CGSize(width: 172, height: 76)],
    ].map { sizes in
        Dictionary(uniqueKeysWithValues: sizes.map { shape, size in
            let margin: CGFloat = shape == .underClock ? 0 : 16
            let below = shape == .large ? size.height * WidgetShape.clear : margin
            return (shape, CGSize(width: size.width - 2 * margin, height: size.height - margin - below))
        })
    }

    private func words(_ text: String, _ shape: WidgetShape, author: String = "Seneca", phone: Int = 1) -> WidgetWords {
        WidgetWords(DailyPage(id: UUID(), text: text, author: author), shape, in: phones[phone][shape]!)
    }

    func testEveryNewQuoteFits() throws {
        let quotes = try XCTUnwrap(Catalog.shipped).quotes
        for (phone, rooms) in phones.enumerated() {
            for (shape, room) in rooms {
                var cut: [Int] = []
                for quote in quotes {
                    let words = WidgetWords(DailyPage(id: quote.id, text: quote.text, author: quote.author, source: quote.source), shape, in: room)
                    let name = "\(quote.text.prefix(40)) on \(shape) \(phone)"
                    var height = CGFloat(words.quote.lines.count) * words.step
                    if !words.author.isEmpty { height += WidgetWords.gap(shape) + WidgetWords.height(ofCredit: WidgetWords.authorSize(shape)) }
                    if !words.source.isEmpty { height += WidgetWords.height(ofCredit: WidgetWords.sourceSize) }
                    XCTAssertLessThanOrEqual(height, room.height + 0.01, name)
                    XCTAssertLessThanOrEqual(words.quote.frame.width, room.width + 0.5, name)
                    if words.quote.isCut {
                        cut.append(quote.text.count)
                    } else {
                        // Nothing is missing, and lines only end between words or at a dash.
                        XCTAssertEqual(words.quote.lines.joined().filter { !$0.isWhitespace }, quote.text.filter { !$0.isWhitespace }, name)
                        let whole = Set(quote.text.split(whereSeparator: \.isWhitespace)), dashes: Set<Character> = ["-", "\u{2013}", "\u{2014}"]
                        for (line, next) in zip(words.quote.lines, words.quote.lines.dropFirst()) {
                            let last = try XCTUnwrap(line.split(separator: " ").last, name)
                            let isWhole = whole.contains(last) || last.contains { dashes.contains($0) } || next.first.map(dashes.contains) == true
                            XCTAssertTrue(isWhole, "\(last) is only part of a word in \(name)")
                        }
                    }
                }
                let shortest = cut.min() ?? .max
                switch shape {
                case .small: XCTAssertGreaterThan(shortest, 95, "Small cuts short quotes on \(phone)")
                case .medium: XCTAssertGreaterThan(shortest, 180, "Medium cuts short quotes on \(phone)")
                case .large: XCTAssertEqual(cut, [], "Large has room for all of them")
                case .underClock, .aboveClock: XCTAssertGreaterThan(shortest, 75, "The Lock Screen cuts short quotes on \(phone)")
                }
            }
        }
    }

    func testShortQuotesAreLarge() {
        for (shape, size) in [(WidgetShape.small, 20.0), (.medium, 21), (.large, 32), (.underClock, 15)] {
            XCTAssertEqual(words("Be still.", shape).quote.size, size)
        }
    }

    func testAWordStaysWhole() {
        let words = words("Incomprehensibilities remain", .small)
        XCTAssertEqual(words.quote.lines, ["Incomprehensibilities", "remain"])
        XCTAssertLessThan(words.quote.size, 20)
    }

    func testTheAuthorMakesRoomOnTheLockScreen() {
        let short = "Begin at once to live."
        let middle = "If one man conquer in battle a thousand times thousand men, and if another conquer himself, he is the greatest of conquerors."
        let long = Array(repeating: short, count: 12).joined(separator: " ")
        XCTAssertEqual(words(short, .underClock).author, "Seneca")
        XCTAssertEqual(words(middle, .underClock).author, "")
        XCTAssertFalse(words(middle, .underClock).quote.isCut)
        // The end is missing either way.
        XCTAssertEqual(words(long, .underClock).author, "Seneca")
        XCTAssertEqual(words(long, .underClock).quote.lines.last?.last, "\u{2026}")
    }

    func testOnlyTheLargeOneKeepsTheLinesOfAPoem() {
        let poem = "There is no frigate like a book\nTo take us lands away"
        XCTAssertEqual(words(poem, .large).quote.lines, poem.components(separatedBy: "\n"))
        XCTAssertTrue(words(poem, .large).quote.isLastItalic)
        XCTAssertGreaterThan(words(poem, .small).quote.lines.count, 2)
    }

    /// Every theme gives each widget its own look, also before there is a quote.
    func testEveryWidgetIsDrawn() throws {
        let page = DailyPage(id: UUID(), text: "Begin at once to live, and count each separate day as a separate life.", author: "Seneca", source: "Letters")
        let margins = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        for shape in [WidgetShape.small, .medium, .large] {
            var pictures: Set<Data> = []
            for theme in ByheartTheme.allCases {
                for page in [page, nil] {
                    let view = DailyWidgetView(page, shape, margins: margins)
                        .background { DailyWidgetBackground(page, shape, margins: margins) }
                        .frame(width: shape == .small ? 158 : 338, height: shape == .large ? 354 : 158)
                        .environment(\.byheartPalette, theme.palette)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    pictures.insert(try XCTUnwrap(renderer.uiImage?.pngData(), "\(shape) in \(theme.name)"))
                }
            }
            XCTAssertEqual(pictures.count, 2 * ByheartTheme.allCases.count, "\(shape) looks the same in two themes")
        }
    }
}
