import ByheartCore
import SwiftUI
import UIKit
import XCTest
@testable import ByheartKit

@MainActor
final class PictureTests: XCTestCase {
    private static let quotes = Catalog.shipped?.quotes ?? []
    private let boat = quotes.max { $0.text.count < $1.text.count }?.draft ?? QuoteDraft()
    private let poem = QuoteDraft(text: "There is no frigate like a book\nTo take us lands away", author: "Emily Dickinson")

    private func long(_ times: Int) -> QuoteDraft {
        QuoteDraft(text: Array(repeating: boat.text, count: times).joined(separator: " "), author: boat.author, source: boat.source)
    }

    // MARK: Words

    func testEveryNewQuoteFitsBothShapes() {
        XCTAssertGreaterThan(Self.quotes.count, 200)
        for shape in PictureShape.allCases {
            for quote in Self.quotes {
                let words = PictureWords(quote.draft, shape: shape)
                XCTAssertFalse(words.quote.isCut, "\(shape): \(quote.text)")
                XCTAssertEqual(words.quote.frame.minY, shape.top)
                let edge = PictureShape.width - PictureShape.side
                XCTAssertLessThanOrEqual(words.quote.frame.maxX, edge)
                // The source at the bottom, the author above it, and the quote above both with some air in between.
                var end = shape.height - shape.bottom
                for line in words.credit {
                    XCTAssertFalse(line.isCut, quote.source)
                    XCTAssertEqual(line.frame.maxY, end, accuracy: 0.01)
                    end = line.frame.minY - 3
                }
                XCTAssertLessThanOrEqual(words.quote.frame.maxY, end - 25)
            }
        }
    }

    func testTheSizeFollowsTheLength() {
        func size(_ text: String, _ shape: PictureShape = .square) -> CGFloat {
            PictureWords(QuoteDraft(text: text, author: "Thoreau"), shape: shape).quote.size
        }
        XCTAssertEqual(size("Simplify, simplify."), PictureWords.largest)
        XCTAssertLessThan(size(boat.text), 20)
        XCTAssertGreaterThan(size(boat.text, .tall), size(boat.text))
        // One word stays on one line, and languages without spaces are not taken for one long word.
        let word = PictureWords(QuoteDraft(text: "Donaudampfschifffahrtsgesellschaft"), shape: .square).quote
        XCTAssertLessThan(word.size, 20)
        XCTAssertLessThan(word.frame.height, word.size * 2)
        XCTAssertGreaterThan(size("\u{5343}\u{91CC}\u{4E4B}\u{884C}\u{FF0C}\u{59CB}\u{4E8E}\u{8DB3}\u{4E0B}\u{3002}\u{5343}\u{91CC}\u{4E4B}\u{884C}\u{FF0C}\u{59CB}\u{4E8E}\u{8DB3}\u{4E0B}\u{3002}"), 30)
    }

    func testAPoemKeepsItsLines() {
        for shape in PictureShape.allCases {
            let words = PictureWords(poem, shape: shape).quote
            XCTAssertGreaterThanOrEqual(words.size, 18)
            XCTAssertLessThan(words.frame.height, words.size * 3.4, "It takes more than two lines")
        }
    }

    func testAShortLastWordIsNotLeftAlone() {
        func words(_ text: String) -> String { PictureWords(QuoteDraft(text: text), shape: .square).quote.text.string }
        XCTAssertEqual(words("but that we waste much of it."), "but that we waste much of\u{00A0}it.")
        XCTAssertEqual(words("Be still."), "Be\u{00A0}still.")
        // Not when the two together are long, or in a poem, which has its own lines.
        for text in ["Simplify, simplify.", "Too much internationalization now.", "One", poem.text] {
            XCTAssertEqual(words(text), text)
        }
    }

    func testAQuoteThatIsTooLongIsCut() {
        XCTAssertTrue(PictureWords(long(2), shape: .square).quote.isCut)
        XCTAssertFalse(PictureWords(long(2), shape: .tall).quote.isCut)
        let words = PictureWords(long(9), shape: .tall)
        XCTAssertTrue(words.quote.isCut)
        XCTAssertLessThan(words.quote.frame.maxY, words.credit[1].frame.minY)
        let endless = PictureWords(QuoteDraft(text: "Words", source: long(1).text), shape: .square)
        XCTAssertFalse(endless.quote.isCut)
        XCTAssertLessThan(endless.credit[0].frame.height, 40)
    }

    // MARK: Squares

    func testSquaresAreFaintBehindTheWords() {
        let nameless = QuoteDraft(text: boat.text)
        for draft in [boat, poem, nameless, long(9), QuoteDraft(text: nameless.text, author: long(1).text)] {
            for shape in PictureShape.allCases {
                let words = PictureWords(draft, shape: shape), all = CGRect(x: 0, y: 0, width: PictureShape.width, height: shape.height)
                let quote = words.quote.frame, credit = words.credit.map(\.frame)
                for seed in [12.0, 345, 678] {
                    var count = 0, strays = 0, behindQuote = 0.0, behindCredit = 0.0, strongest = 0.0
                    words.squares(seed: seed) { square, opacity in
                        count += 1
                        if !all.contains(square) { strays += 1 }
                        if square.minY < quote.maxY { behindQuote = max(behindQuote, opacity) }
                        if credit.contains(where: { $0.intersects(square) }) { behindCredit = max(behindCredit, opacity) }
                        strongest = max(strongest, opacity)
                    }
                    XCTAssertGreaterThan(count, 500, "Too little to see")
                    XCTAssertEqual(strays, 0, "Squares outside of the picture")
                    XCTAssertLessThan(behindQuote, Halftone.behindWords + 0.001)
                    XCTAssertLessThan(behindCredit, Halftone.behindWords + 0.02)
                    XCTAssertLessThanOrEqual(strongest, Halftone.strongest)
                }
            }
        }
    }

    // MARK: Pixels

    private struct Pixels {
        let width, height: Int
        private var bytes: [UInt8]

        init(_ image: UIImage) throws {
            let picture = try XCTUnwrap(image.cgImage), space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
            let (width, height) = (picture.width, picture.height)
            (self.width, self.height) = (width, height)
            bytes = Array(repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes {
                CGContext(
                    data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )?.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }

        /// How many pixels in `area`, in points, have about this colour. Its parts go from 0 to 1.
        func count(_ color: [Double], in area: CGRect) -> Int {
            let area = area.applying(CGAffineTransform(scaleX: PictureShape.scale, y: PictureShape.scale)).integral
            let (red, green, blue) = (Int(color[0] * 255), Int(color[1] * 255), Int(color[2] * 255))
            var count = 0
            for y in max(0, Int(area.minY))..<min(height, Int(area.maxY)) {
                for x in max(0, Int(area.minX))..<min(width, Int(area.maxX)) {
                    let start = (y * width + x) * 4
                    if abs(Int(bytes[start]) - red) < 5, abs(Int(bytes[start + 1]) - green) < 5, abs(Int(bytes[start + 2]) - blue) < 5 { count += 1 }
                }
            }
            return count
        }
    }

    func testThePictureShowsEverythingInTheColorsOfTheTheme() throws {
        let id = try XCTUnwrap(UUID(uuidString: "465A31F3-C3FD-527F-980F-2B8BC380DE5D"))
        for (theme, scheme) in [(ByheartTheme.system, ColorScheme.light), (.system, .dark), (.ember, .light), (.tide, .dark)] {
            var environment = EnvironmentValues()
            environment.colorScheme = theme.palette.scheme ?? scheme
            func layer(_ color: Color, over below: [Double] = [0, 0, 0]) -> [Double] {
                let color = color.resolve(in: environment), amount = Double(color.opacity)
                return zip([color.red, color.green, color.blue], below).map { Double($0) * amount + $1 * (1 - amount) }
            }
            let card = layer(theme.palette.header, over: layer(theme.palette.surface)), ink = layer(theme.palette.text)
            for shape in PictureShape.allCases {
                let picture = QuotePicture(boat, id: id, shape: shape, palette: theme.palette, scheme: scheme)
                XCTAssertFalse(picture.isCut)
                let pixels = try Pixels(picture.image), name = "\(theme.rawValue), \(scheme), \(shape)"
                XCTAssertEqual([pixels.width, pixels.height], [1080, shape == .square ? 1080 : 1920])
                XCTAssertEqual(picture.image.size, CGSize(width: 360, height: shape.height))
                // The squares start one point in from every edge.
                XCTAssertEqual(pixels.count(card, in: CGRect(x: 0, y: 0, width: 360, height: 1)), 3240, "\(name): the edge is not \(card)")
                // Down to the last line of the quote, and the author and source.
                let words = PictureWords(boat, shape: shape), quote = words.quote.frame
                let line = words.quote.size * 1.3
                for place in [CGRect(x: quote.minX, y: quote.maxY - line, width: quote.width, height: line)] + words.credit.map(\.frame) {
                    XCTAssertGreaterThan(pixels.count(ink, in: place), 300, "\(name): words are missing at \(place)")
                }
                XCTAssertEqual(pixels.count(ink, in: CGRect(x: 0, y: 0, width: 360, height: quote.minY)), 0, name)
            }
        }
    }

    func testTheSameQuoteAlwaysGivesTheSamePicture() {
        func png(_ id: UUID) -> Data? {
            QuotePicture(poem, id: id, shape: .square, palette: ByheartTheme.ember.palette, scheme: .dark).image.pngData()
        }
        let one = UUID(), two = UUID()
        XCTAssertEqual(png(one), png(one))
        XCTAssertNotEqual(png(one), png(two))
    }
}
