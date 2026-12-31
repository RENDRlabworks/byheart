import ByheartCore
import SwiftUI
import UIKit

/// A quote as a picture to share, in the look of the quote of the day.
@MainActor
public struct QuotePicture {
    public let image: UIImage
    /// The quote is too long, and its end is missing.
    public let isCut: Bool

    /// `scheme` matters only to the System theme, which has a light and a dark side.
    public init(_ quote: QuoteDraft, id: UUID, shape: PictureShape, palette: ThemePalette, scheme: ColorScheme) {
        let words = PictureWords(quote, shape: shape)
        var environment = EnvironmentValues()
        environment.colorScheme = palette.scheme ?? scheme
        func ink(_ color: Color) -> UIColor {
            let color = color.resolve(in: environment)
            return UIColor(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.opacity))
        }

        let size = CGSize(width: PictureShape.width, height: shape.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = PictureShape.scale
        format.opaque = true
        format.preferredRange = .standard
        image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            for color in [palette.surface, palette.header] {
                context.setFillColor(ink(color).cgColor)
                context.fill(CGRect(origin: .zero, size: size))
            }
            context.setFillColor(ink(palette.primary).cgColor)
            words.squares(seed: Halftone.seed(for: id)) { square, opacity in
                context.setAlpha(opacity)
                // Each on its own, because thousands in one path come out with stray pixels.
                context.addPath(CGPath(roundedRect: square, cornerWidth: DotField.corner, cornerHeight: DotField.corner, transform: nil))
                context.fillPath()
            }
            context.setAlpha(1)
            for block in [words.quote] + words.credit { block.draw(in: ink(palette.text)) }
        }
        isCut = words.quote.isCut
    }
}

/// Where the words of a picture go, and how large they are.
@MainActor
struct PictureWords {
    static let largest: CGFloat = 44
    static let smallest: CGFloat = 14
    /// Lines of a poem stay whole down to this size. Below it they wrap.
    private static let smallestPoem: CGFloat = 18

    let shape: PictureShape
    let quote: PictureText
    /// The source and the author, from the bottom up.
    let credit: [PictureText]

    init(_ draft: QuoteDraft, shape: PictureShape) {
        let width = PictureShape.width - 2 * PictureShape.side
        var credit: [PictureText] = []
        var end = shape.height - shape.bottom
        for (text, face, size) in [(draft.source, Geist.regular, 14.0), (draft.author, Geist.semibold, 15.0)] where !text.isEmpty {
            let block = PictureText(text, face, size, at: CGPoint(x: PictureShape.side, y: 0), width: width * 0.78, height: size * 2.8)
            credit.append(block.moved(to: end - block.frame.height))
            end -= Double(block.frame.height) + 3
        }
        self.shape = shape
        self.credit = credit

        let room = end - (credit.isEmpty ? 0 : 25) - shape.top
        let text = Self.tied(draft.text, width: width)
        func quote(_ size: CGFloat) -> PictureText {
            // Loose under small words, tight under large ones.
            let spacing = size * 0.18 * min(1, max(0, (Self.largest - size) / 22))
            return PictureText(
                text, .medium, size, spacing: spacing, at: CGPoint(x: PictureShape.side, y: shape.top), width: width, height: room
            )
        }
        var best = quote(Self.smallest)
        if !best.isCut {
            var size = max(Self.smallest, Self.largestSize(for: text, width: width).rounded(.down))
            best = quote(size)
            while best.isCut, size > Self.smallest {
                size -= 1
                best = quote(size)
            }
        }
        self.quote = best
    }

    /// The faint squares behind the words and the bright ones in the corner, which begins where the quote ends.
    func squares(seed: Double, _ put: (CGRect, Double) -> Void) {
        let width = PictureShape.width, height = shape.height
        let corner = min(shape.corner, height - Double(quote.frame.maxY))
        let time = Halftone.fullestTime(width: width, height: height, seed: seed, corner: corner)
        let left = DotField.left(in: width), dot = DotField.dot
        Halftone.squares(
            width: width, height: height, time: time, seed: seed, wordsEnd: credit.map { Double($0.frame.maxX) }.max() ?? 0, corner: corner
        ) { column, row, opacity in
            let place = CGPoint(x: left + Double(column) * DotField.pitch, y: height - 1 - dot - Double(row) * DotField.pitch)
            put(CGRect(origin: place, size: CGSize(width: dot, height: dot)), opacity)
        }
    }

    /// Ties a short last word to the one before it, so that it never ends up on a line of its own.
    private static func tied(_ text: String, width: CGFloat) -> String {
        guard !text.contains(where: \.isNewline), let space = text.lastIndex(of: " "), text[space...].count <= 7 else { return text }
        let start = text[..<space].lastIndex(of: " ") ?? text.startIndex
        guard size(filling: [String(text[start...])], width: width) >= largest else { return text }
        return text.replacingCharacters(in: space...space, with: "\u{00A0}")
    }

    /// The size at which the widest of these fills a line.
    private static func size(filling words: [String], width: CGFloat) -> CGFloat {
        let widest = words.map { NSAttributedString(string: $0, attributes: [.font: PictureText.font(.medium, 100)]).size().width }.max() ?? 0
        return widest > 0 ? 100 * width / widest : largest
    }

    /// The size at which the longest word still fits on a line, and the longest line of a poem too.
    private static func largestSize(for text: String, width: CGFloat) -> CGFloat {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, range, _ in
            // With the punctuation around it, which the word itself leaves out.
            words.append(text[range].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let limit = min(largest, size(filling: words, width: width))
        let lines = text.components(separatedBy: .newlines)
        guard lines.count > 1 else { return limit }
        let poem = size(filling: lines, width: width)
        return poem >= smallestPoem ? min(limit, poem) : limit
    }
}

/// A few lines of text in a fixed place.
@MainActor
struct PictureText {
    let size: CGFloat
    /// As wide and high as the text itself.
    private(set) var frame: CGRect
    let isCut: Bool
    let text: NSAttributedString
    private let width: CGFloat
    private static let reading: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// Text higher than `height` is cut there, and ends in an ellipsis.
    init(_ text: String, _ face: Geist, _ size: CGFloat, spacing: CGFloat = 0, at place: CGPoint, width: CGFloat, height: CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = spacing
        // Like labels do it, which avoids a last line with a single word.
        paragraph.lineBreakStrategy = .standard
        self.text = NSAttributedString(string: text, attributes: [.font: Self.font(face, size), .paragraphStyle: paragraph])
        self.size = size
        self.width = width
        let needed = self.text.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: Self.reading, context: nil
        ).size
        isCut = needed.height.rounded(.up) > height
        frame = CGRect(origin: place, size: CGSize(width: min(width, needed.width.rounded(.up)), height: min(height, needed.height.rounded(.up))))
    }

    func moved(to y: CGFloat) -> PictureText {
        var copy = self
        copy.frame.origin.y = y
        return copy
    }

    func draw(in color: UIColor) {
        let colored = NSMutableAttributedString(attributedString: text)
        colored.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: colored.length))
        // Across the full width it was measured in, or lines could break elsewhere. Text that fits gets room to spare,
        // so that a fraction of a point never costs it the last line.
        let box = CGRect(origin: frame.origin, size: CGSize(width: width, height: frame.height + (isCut ? 0 : size)))
        colored.draw(with: box, options: isCut ? Self.reading.union(.truncatesLastVisibleLine) : Self.reading, context: nil)
    }

    static func font(_ face: Geist, _ size: CGFloat) -> UIFont {
        Geist.register()
        return UIFont(name: face.rawValue, size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}
