import ByheartCore
import CoreText
import SwiftUI
import UIKit

/// A quote as a picture to share, in the colours of the theme and with its ribbon.
@MainActor
public struct QuotePicture {
    public let image: UIImage
    /// The quote is too long, and its end is missing.
    public let isCut: Bool

    /// The distance between the dots of the ribbon.
    private static let pitch = 4.4

    /// `scheme` matters only to the System theme, which has a light and a dark side.
    public init(_ quote: QuoteDraft, shape: PictureShape, palette: ThemePalette, scheme: ColorScheme) {
        let words = PictureWords(quote, shape: shape)
        var environment = EnvironmentValues()
        environment.colorScheme = palette.scheme ?? scheme
        func ink(_ color: Color) -> UIColor {
            let color = color.resolve(in: environment)
            return UIColor(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.opacity))
        }
        let text = ink(palette.text), primary = ink(palette.primary), second = ink(palette.ribbon)

        let size = CGSize(width: PictureShape.width, height: shape.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = PictureShape.scale
        format.opaque = true
        format.preferredRange = .standard
        image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(ink(palette.canvas).cgColor)
            context.fill(CGRect(origin: .zero, size: size))

            for dot in palette.art.dots(width: words.ribbon.width, height: words.ribbon.height, pitch: Self.pitch) {
                context.setFillColor((dot.isAccent ? second : primary).cgColor)
                // Each on its own, because thousands in one path come out with stray pixels.
                context.fillEllipse(in: CGRect(
                    x: dot.x - dot.radius, y: words.ribbon.minY + dot.y - dot.radius, width: 2 * dot.radius, height: 2 * dot.radius
                ))
            }
            context.setFillColor(primary.cgColor)
            context.addPath(Self.quoteMark(in: shape.mark))
            context.fillPath()

            words.quote.draw(in: text, context)
            words.author?.draw(in: text, context)
            words.source?.draw(in: ink(palette.source), context)
            Self.drawLogo(for: shape, in: text, context)
        }
        isCut = words.quote.isCut
    }

    /// One half of the quote mark, 50 high. The same shape is cut out of the B in the logo.
    private static let halfMark: [(x: Double, y: Double)] = [(0, 50), (0, 18.5), (18, 0), (35.5, 0), (28.5, 18.5), (44, 18.5), (44, 50)]

    private static func quoteMark(in rows: ClosedRange<Double>) -> CGPath {
        let unit = (rows.upperBound - rows.lowerBound) / 50, path = CGMutablePath()
        for left in [0, 51.5] {
            let corners = halfMark.map { CGPoint(x: PictureShape.side + (left + $0.x) * unit, y: rows.lowerBound + $0.y * unit) }
            path.move(to: CGPoint(x: (corners[0].x + corners[6].x) / 2, y: corners[0].y))
            for index in corners.indices {
                path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % corners.count], radius: 1.65 * unit)
            }
            path.closeSubpath()
        }
        return path
    }

    private static func drawLogo(for shape: PictureShape, in color: UIColor, _ context: CGContext) {
        let top = shape.logo.lowerBound, height = shape.logo.upperBound - top
        let name = PictureText("ByHeart", .geist, size: height * 0.84, width: PictureShape.width)
        let mark = CGSize(width: height * 12 / 13, height: height), space = height * 0.24
        let left = shape == .square ? PictureShape.width - PictureShape.side - name.frame.width - space - mark.width : PictureShape.side
        context.interpolationQuality = .high
        UIImage(named: "Mark", in: .module, compatibleWith: nil)?.withTintColor(color).draw(in: CGRect(origin: CGPoint(x: left, y: top), size: mark))
        name.moved(to: CGPoint(x: left + mark.width + space, y: top + (height - name.frame.height) / 2)).draw(in: color, context)
    }
}

/// Where everything in a picture goes, and how large the words are.
@MainActor
struct PictureWords {
    static let largest: CGFloat = 36
    static let smallest: CGFloat = 13
    /// Lines of a poem stay whole down to this size. Below it they wrap.
    private static let smallestPoem: CGFloat = 18

    let quote: PictureText
    let author, source: PictureText?
    /// Reaches from the left edge to the right.
    let ribbon: CGRect

    init(_ draft: QuoteDraft, shape: PictureShape) {
        let width = PictureShape.width - 2 * PictureShape.side
        func credit(_ text: String) -> PictureText? {
            text.isEmpty ? nil : PictureText(text, .geist, size: 13, width: width, most: 2)
        }
        let author = credit(draft.author), source = credit(draft.source)
        let between: CGFloat = 9
        let credits = [author, source].compactMap { $0?.frame.height }, creditHeight = credits.reduce(0, +) + between * CGFloat(max(0, credits.count - 1))

        /// What comes after the last line of the quote: air, the author and the source, or just the tails of its letters.
        func below(_ size: CGFloat) -> CGFloat { credits.isEmpty ? size * 0.3 : PictureText.mix(size, small: 24, large: 30) + creditHeight }
        /// How many lines there is room for.
        func most(_ size: CGFloat) -> Int {
            let least = size >= 20 ? shape.leastRibbon.large : shape.leastRibbon.small
            let room = CGFloat(shape.ribbon.upperBound - least - shape.gap - shape.top) - below(size)
            return max(1, Int((room - size * 0.7) / PictureText.step(size)) + 1)
        }

        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines), isPoem = text.contains(where: \.isNewline)
        // Two words are enough for two lines, so that nearly every quote ends in italics.
        let least = !isPoem && text.contains(where: \.isWhitespace) ? 2 : 1
        func lines(_ size: CGFloat) -> Int { max(least, PictureText.lines(of: text, .fraunces, size: size, width: width).count) }
        var size = Self.largestSize(for: text, isPoem: isPoem, width: width)
        while size > Self.smallest, lines(size) > most(size) { size -= 1 }

        let place = CGPoint(x: PictureShape.side, y: shape.top)
        // Large letters have some air on their left, which would make them look moved in.
        quote = PictureText(text, .fraunces, size: size, width: width, least: least, most: most(size), isBalanced: !isPoem)
            .moved(to: CGPoint(x: place.x - size * 0.02, y: place.y))
        var end = quote.frame.maxY + (credits.isEmpty ? 0 : below(size) - creditHeight)
        func next(_ text: PictureText?) -> PictureText? {
            guard let text else { return nil }
            defer { end += text.frame.height + between }
            return text.moved(to: CGPoint(x: place.x, y: end))
        }
        self.author = next(author)
        self.source = next(source)
        let top = max(shape.ribbon.lowerBound, quote.frame.maxY + below(size) + shape.gap)
        ribbon = CGRect(x: 0, y: top, width: PictureShape.width, height: shape.ribbon.upperBound - top)
    }

    /// The size at which the longest word still fits on a line, and the longest line of a poem too.
    static func largestSize(for text: String, isPoem: Bool, width: CGFloat) -> CGFloat {
        func size(for parts: [String], from start: CGFloat, to end: CGFloat) -> CGFloat {
            let widest = parts.max { PictureText.width(of: $0, .fraunces, size: largest) < PictureText.width(of: $1, .fraunces, size: largest) } ?? ""
            var size = start
            while size > end, PictureText.width(of: widest, .fraunces, size: size) > width { size -= 1 }
            return size
        }
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, range, _ in
            // With the punctuation around it, which the word itself leaves out.
            words.append(text[range].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let limit = size(for: words, from: largest, to: smallest)
        guard isPoem, limit >= smallestPoem else { return limit }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init), poem = size(for: lines, from: limit, to: smallestPoem - 1)
        return poem >= smallestPoem ? poem : limit
    }
}

/// A few lines of text in a fixed place, for pictures and widgets. The lines are broken here and not by the system, so that they can be
/// equally long, and so that the last line of a quote can be in italics.
@MainActor
struct PictureText {
    enum Face { case geist, medium, fraunces }

    let lines: [String]
    let size: CGFloat
    /// From the top of the capitals down to the last line, and as wide as the widest line.
    private(set) var frame: CGRect
    /// There is more text than there are lines for.
    let isCut: Bool
    let isLastItalic: Bool
    private let face: Face
    private let step: CGFloat

    /// Between `least` and `most` lines. Balanced lines are as short as their number allows.
    init(_ text: String, _ face: Face, size: CGFloat, width: CGFloat, least: Int = 1, most: Int = .max, isBalanced: Bool = false) {
        var lines = Self.lines(of: text, face, size: size, width: width)
        let isCut = lines.count > most
        if isCut {
            lines = Array(lines.prefix(most))
            lines[most - 1] = Self.shortened(lines[most - 1]) { Self.width(of: $0, face, size: size) <= width }
        } else if isBalanced, case let count = max(least, lines.count), count > 1 {
            // Never narrower than the longest word, or it would be broken.
            var narrow = text.split(whereSeparator: \.isWhitespace).map { Self.width(of: String($0), face, size: size) }.max() ?? width
            var wide = width
            narrow = min(narrow.rounded(.up), wide)
            func fits(_ width: CGFloat) -> Bool { Self.lines(of: text, face, size: size, width: width).count <= count }
            if fits(narrow) { wide = narrow }
            while wide - narrow > 0.5 {
                let middle = (narrow + wide) / 2
                if fits(middle) { wide = middle } else { narrow = middle }
            }
            lines = Self.lines(of: text, face, size: size, width: wide)
        }
        let isLastItalic = face == .fraunces && !isCut && lines.count > 1
            && Self.width(of: lines[lines.count - 1], face, size: size, isItalic: true) <= width
        self.lines = lines
        self.size = size
        self.isCut = isCut
        self.isLastItalic = isLastItalic
        self.face = face
        let widths = lines.enumerated().map { Self.width(of: $1, face, size: size, isItalic: isLastItalic && $0 == lines.count - 1) }
        step = face == .fraunces ? Self.step(size) : size * 1.4
        let height = Self.font(face, size).capHeight + CGFloat(lines.count - 1) * step
        frame = CGRect(x: 0, y: 0, width: widths.max() ?? 0, height: height)
    }

    func moved(to place: CGPoint) -> PictureText {
        var copy = self
        copy.frame.origin = place
        return copy
    }

    /// The name of the font for this line.
    func fontName(ofLine index: Int) -> String {
        Self.fontName(face, isItalic: isLastItalic && index == lines.count - 1)
    }

    var tracking: CGFloat { Self.tracking(face, size) }

    func draw(in color: UIColor, _ context: CGContext) {
        context.saveGState()
        context.setFillColor(color.cgColor)
        // Core Text counts upwards.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let first = frame.minY + Self.font(face, size).capHeight
        for (index, line) in lines.enumerated() {
            let isItalic = isLastItalic && index == lines.count - 1
            context.textPosition = CGPoint(x: frame.minX, y: first + CGFloat(index) * step)
            CTLineDraw(CTLineCreateWithAttributedString(Self.styled(line, face, size, isItalic: isItalic)), context)
        }
        context.restoreGState()
    }

    // MARK: Measuring

    /// From one line of a quote to the next: loose for small words, tight for large ones.
    static func step(_ size: CGFloat) -> CGFloat { size * mix(size, small: 1.32, large: 1.15) }

    /// A value for the smallest words, one for large ones, and everything in between.
    static func mix(_ size: CGFloat, small: CGFloat, large: CGFloat) -> CGFloat {
        small + (large - small) * min(1, max(0, (size - PictureWords.smallest) / (32 - PictureWords.smallest)))
    }

    /// Where the text breaks when no line gets wider than `width`. Its own line breaks stay.
    static func lines(of text: String, _ face: Face, size: CGFloat, width: CGFloat) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).flatMap { paragraph -> [String] in
            let styled = styled(String(paragraph), face, size), setter = CTTypesetterCreateWithAttributedString(styled)
            var lines: [String] = [], start = 0
            repeat {
                let count = min(max(1, CTTypesetterSuggestLineBreak(setter, start, Double(width))), styled.length - start)
                let line = styled.attributedSubstring(from: NSRange(location: start, length: count)).string
                lines.append(line.trimmingCharacters(in: .whitespaces))
                start += count
            } while start < styled.length
            return lines
        }
    }

    static func width(of line: String, _ face: Face, size: CGFloat, isItalic: Bool = false) -> CGFloat {
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(styled(line, face, size, isItalic: isItalic)), nil, nil, nil)
    }

    private static func shortened(_ line: String, fits: (String) -> Bool) -> String {
        var line = line
        while true {
            while let last = line.last, last.isWhitespace || last.isPunctuation { line.removeLast() }
            if line.isEmpty || fits(line + "\u{2026}") { return line + "\u{2026}" }
            line.removeLast()
        }
    }

    private static func styled(_ line: String, _ face: Face, _ size: CGFloat, isItalic: Bool = false) -> NSAttributedString {
        NSAttributedString(string: line, attributes: [
            .font: font(face, size, isItalic: isItalic),
            .kern: tracking(face, size),
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ])
    }

    /// Large words of a quote look better a little closer together.
    private static func tracking(_ face: Face, _ size: CGFloat) -> CGFloat {
        face == .fraunces ? size * mix(size, small: 0, large: -0.025) : 0
    }

    private static func font(_ face: Face, _ size: CGFloat, isItalic: Bool = false) -> UIFont {
        UIFont(name: fontName(face, isItalic: isItalic), size: size) ?? .systemFont(ofSize: size)
    }

    private static func fontName(_ face: Face, isItalic: Bool) -> String {
        if face == .fraunces { Fraunces.register() } else { Geist.register() }
        return switch face {
        case .geist: Geist.regular.rawValue
        case .medium: Geist.medium.rawValue
        case .fraunces: (isItalic ? Fraunces.italic : .regular).rawValue
        }
    }
}
