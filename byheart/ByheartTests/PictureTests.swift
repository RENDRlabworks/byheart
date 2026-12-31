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
                let words = PictureWords(quote.draft, shape: shape), name = "\(shape): \(quote.text)"
                XCTAssertFalse(words.quote.isCut, name)
                XCTAssertTrue(words.quote.isLastItalic, name)
                XCTAssertEqual(words.quote.frame.minY, shape.top)
                XCTAssertLessThanOrEqual(words.quote.frame.maxX, PictureShape.width - PictureShape.side + 0.5, name)
                XCTAssertEqual(words.quote.lines.joined().filter { !$0.isWhitespace }, quote.text.filter { !$0.isWhitespace })
                // From the top down: the quote, the author, the source and the ribbon, with some air in between.
                var end = words.quote.frame.maxY + 14
                for line in [words.author, words.source].compactMap({ $0 }) {
                    XCTAssertFalse(line.isCut, quote.source)
                    XCTAssertGreaterThanOrEqual(line.frame.minY, end, name)
                    end = line.frame.maxY + 8
                }
                XCTAssertGreaterThanOrEqual(words.ribbon.minY, end, name)
                XCTAssertGreaterThanOrEqual(words.ribbon.height, shape.leastRibbon.small - 0.01, name)
                XCTAssertEqual(words.ribbon.maxY, shape.ribbon.upperBound, accuracy: 0.01)
            }
        }
    }

    func testLinesAreBalanced() {
        func lines(_ text: String, _ shape: PictureShape = .tall) -> [String] { PictureWords(QuoteDraft(text: text), shape: shape).quote.lines }
        for shape in PictureShape.allCases {
            XCTAssertEqual(lines("We need the tonic of wildness.", shape), ["We need the", "tonic of wildness."])
        }
        XCTAssertEqual(lines("Simplify, simplify."), ["Simplify,", "simplify."])
        XCTAssertEqual(lines("Be still."), ["Be", "still."])
        // Never through a word, even if that would make both lines shorter.
        XCTAssertEqual(lines("Extraordinary claims"), ["Extraordinary", "claims"])
        XCTAssertEqual(lines("  Words\n"), ["Words"])
        XCTAssertFalse(PictureWords(QuoteDraft(text: "Words"), shape: .square).quote.isLastItalic)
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
        XCTAssertEqual(word.lines.count, 1)
        XCTAssertLessThan(word.size, 22)
        XCTAssertGreaterThan(size("\u{5343}\u{91CC}\u{4E4B}\u{884C}\u{FF0C}\u{59CB}\u{4E8E}\u{8DB3}\u{4E0B}\u{3002}\u{5343}\u{91CC}\u{4E4B}\u{884C}\u{FF0C}\u{59CB}\u{4E8E}\u{8DB3}\u{4E0B}\u{3002}"), 23)
    }

    func testAPoemKeepsItsLines() {
        for shape in PictureShape.allCases {
            let words = PictureWords(poem, shape: shape).quote
            XCTAssertGreaterThanOrEqual(words.size, 18)
            XCTAssertEqual(words.lines, poem.text.components(separatedBy: "\n"))
        }
    }

    func testAQuoteThatIsTooLongIsCut() {
        XCTAssertTrue(PictureWords(long(2), shape: .square).quote.isCut)
        XCTAssertFalse(PictureWords(long(2), shape: .tall).quote.isCut)
        for shape in PictureShape.allCases {
            let words = PictureWords(long(9), shape: shape)
            XCTAssertTrue(words.quote.isCut)
            XCTAssertEqual(words.quote.lines.last?.last, "\u{2026}")
            XCTAssertGreaterThanOrEqual(words.ribbon.height, shape.leastRibbon.small - 0.01)
            XCTAssertLessThan(words.quote.frame.maxY, words.author?.frame.minY ?? 0)
        }
        let endless = PictureWords(QuoteDraft(text: "Words", source: long(1).text), shape: .square)
        XCTAssertFalse(endless.quote.isCut)
        XCTAssertEqual(endless.source?.lines.count, 2)
        XCTAssertEqual(endless.source?.isCut, true)
    }

    func testTheFontsAreThere() {
        Fraunces.register()
        for face in Fraunces.allCases { XCTAssertEqual(UIFont(name: face.rawValue, size: 12)?.fontName, face.rawValue) }
    }

    func testTheSourceCanBeRead() {
        for theme in ByheartTheme.allCases {
            for scheme in [ColorScheme.light, .dark] {
                var environment = EnvironmentValues()
                environment.colorScheme = theme.palette.scheme ?? scheme
                let light = [theme.palette.source, theme.palette.canvas].map { color in
                    let color = color.resolve(in: environment)
                    return 0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen) + 0.0722 * Double(color.linearBlue) + 0.05
                }
                XCTAssertGreaterThan(max(light[0], light[1]) / min(light[0], light[1]), 4.5, "\(theme.name), \(scheme)")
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
        for (theme, scheme) in [(ByheartTheme.system, ColorScheme.light), (.system, .dark), (.inferno, .light), (.lighthouse, .dark)] {
            let palette = theme.palette
            var environment = EnvironmentValues()
            environment.colorScheme = palette.scheme ?? scheme
            func parts(_ color: Color) -> [Double] {
                let color = color.resolve(in: environment)
                return [color.red, color.green, color.blue].map(Double.init)
            }
            let canvas = parts(palette.canvas), ink = parts(palette.text), primary = parts(palette.primary)
            for shape in PictureShape.allCases {
                let picture = QuotePicture(boat, shape: shape, palette: palette, scheme: scheme)
                XCTAssertFalse(picture.isCut)
                let pixels = try Pixels(picture.image), name = "\(theme.name), \(scheme), \(shape)"
                XCTAssertEqual([pixels.width, pixels.height], [1080, shape == .square ? 1080 : 1920])
                XCTAssertEqual(picture.image.size, CGSize(width: 360, height: shape.height))
                XCTAssertEqual(pixels.count(canvas, in: CGRect(x: 0, y: 0, width: 360, height: 20)), 64800, "\(name): the edge is not \(canvas)")

                let words = PictureWords(boat, shape: shape), quote = words.quote.frame
                let author = try XCTUnwrap(words.author).frame, source = try XCTUnwrap(words.source).frame
                func check(_ what: String, _ color: [Double], _ x: Double, _ y: Double, _ width: Double, _ height: Double, over least: Int) {
                    let count = pixels.count(color, in: CGRect(x: x, y: y, width: width, height: height))
                    XCTAssertGreaterThan(count, least, "\(name): the \(what) is missing")
                }
                let mark = shape.mark, logo = shape.logo, tall = logo.upperBound - logo.lowerBound
                check("quote mark", primary, PictureShape.side, mark.lowerBound, 44, mark.upperBound - mark.lowerBound, over: 3000)
                check("first line", ink, quote.minX, quote.minY, quote.width, words.quote.size * 0.7, over: 1000)
                check("last line", ink, quote.minX, quote.maxY - words.quote.size * 0.7, quote.width, words.quote.size * 0.7, over: 1000)
                check("author", ink, author.minX, author.minY, author.width, author.height, over: 300)
                check("source", parts(palette.source), source.minX, source.minY, source.width, source.height, over: 300)
                check("cube of the logo", ink, shape == .square ? 180 : PictureShape.side, logo.lowerBound, shape == .square ? 158 : tall, tall, over: 1200)
                check("name in the logo", ink, shape == .square ? 280 : 50, logo.lowerBound, 58, tall, over: 600)
                check("ribbon", primary, 0, words.ribbon.minY, 360, words.ribbon.height, over: 20000)
                check("ribbon's second colour", parts(palette.ribbon), 0, words.ribbon.minY, 360, words.ribbon.height, over: 5000)
                // Nothing in the space between the source and the ribbon.
                let from = (source.maxY + 5).rounded(.up), to = (words.ribbon.minY - 4).rounded(.down)
                XCTAssertGreaterThan(to, from)
                XCTAssertEqual(pixels.count(canvas, in: CGRect(x: 0, y: from, width: 360, height: to - from)), Int(360 * 9 * (to - from)), name)
            }
        }
    }

    func testTheSameQuoteAlwaysGivesTheSamePicture() {
        func png(_ theme: ByheartTheme) -> Data? {
            QuotePicture(poem, shape: .square, palette: theme.palette, scheme: .dark).image.pngData()
        }
        XCTAssertEqual(png(.inferno), png(.inferno))
        XCTAssertNotEqual(png(.inferno), png(.walden))
    }
}
