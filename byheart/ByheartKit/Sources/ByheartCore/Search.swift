import Foundation

/// The searchable words of one quote, folded once so each keystroke only compares bytes.
public struct SearchText: Equatable, Sendable {
    private let words: [UInt8]
    private let page: [UInt8]

    public init(text: String, author: String, source: String, page: String, note: String, tags: [String]) {
        let fields = [text, author, source, note] + tags
        words = Array(TextFold.fold(fields.joined(separator: "\n")).utf8)
        self.page = Self.numbersApart(TextFold.fold(page))
    }

    func contains(_ term: SearchQuery.Term) -> Bool {
        term.words.allSatisfy { Self.find($0, in: words) } || Self.find(term.page, in: page)
    }

    /// Puts every number on a line of its own. With both sides written like that, "4" does not find page 42.
    static func numbersApart(_ page: some StringProtocol) -> [UInt8] {
        let newline = UInt8(ascii: "\n"), digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        var bytes: [UInt8] = []
        var wasDigit = false
        for byte in page.utf8 {
            if digits.contains(byte) != wasDigit {
                bytes.append(newline)
                wasDigit.toggle()
            }
            bytes.append(byte)
        }
        return wasDigit ? bytes + [newline] : bytes
    }

    private static func find(_ needle: [UInt8], in hay: [UInt8]) -> Bool {
        hay.withUnsafeBytes { hay in
            needle.withUnsafeBytes { pin in
                guard let hayStart = hay.baseAddress, let pinStart = pin.baseAddress else { return pin.isEmpty }
                return memmem(hayStart, hay.count, pinStart, pin.count) != nil
            }
        }
    }
}

/// What was typed in the search box. A quote matches when every word is found somewhere in it, or is its page.
public struct SearchQuery: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public let text: String
        public let isMatch: Bool
    }

    /// One thing to look for. In "page 42" and "p. 42" that is the number, and the word before it only says where.
    struct Term: Equatable, Sendable {
        let words: [[UInt8]]
        let page: [UInt8]
        /// What to highlight.
        let mark: String

        init(_ words: [Substring], page: Substring) {
            self.words = words.map { Array($0.utf8) }
            self.page = SearchText.numbersApart(page)
            mark = words.last.map(String.init) ?? ""
        }
    }

    private static let pageLabels: Set<Substring> = ["p", "p.", "pp", "pp.", "pg", "pg.", "page", "pages"]

    private let terms: [Term]

    public init(_ typed: String) {
        var words = TextFold.fold(typed).split(whereSeparator: \.isWhitespace)[...]
        var terms: [Term] = []
        while let word = words.popFirst() {
            let number = word.drop { !$0.isNumber }
            if Self.pageLabels.contains(word), let next = words.first, Self.isPageNumber(next) {
                // "page 42"
                words.removeFirst()
                terms.append(Term([word, next], page: next))
            } else if !number.isEmpty, Self.pageLabels.contains(word[..<number.startIndex]) {
                // "p.42"
                terms.append(Term([word], page: number))
            } else {
                terms.append(Term([word], page: word))
            }
        }
        self.terms = terms
    }

    /// Digits, or the Roman numerals many books use before the first chapter.
    private static func isPageNumber(_ word: Substring) -> Bool {
        word.first?.isNumber == true || word.allSatisfy("ivxlc".contains)
    }

    public var isEmpty: Bool { terms.isEmpty }

    public func matches(_ text: SearchText) -> Bool {
        terms.allSatisfy(text.contains)
    }

    /// Where the typed words appear in `text`, in order and never overlapping.
    public func ranges(in text: String) -> [Range<String.Index>] {
        guard !isEmpty, !text.isEmpty else { return [] }
        let plain = TextFold.straighten(text)
        var found: [Range<Int>] = []
        for term in terms {
            var start = plain.startIndex
            while start < plain.endIndex,
                  let hit = plain.range(of: term.mark, options: TextFold.options, range: start..<plain.endIndex),
                  !hit.isEmpty {
                found.append(hit.lowerBound.utf16Offset(in: plain)..<hit.upperBound.utf16Offset(in: plain))
                start = hit.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }

        var merged: [Range<Int>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged.map {
            String.Index(utf16Offset: $0.lowerBound, in: text)..<String.Index(utf16Offset: $0.upperBound, in: text)
        }
    }

    /// `text` cut into matched and unmatched pieces that join back into the original.
    public func segments(in text: String) -> [Segment] {
        var pieces: [Segment] = []
        var cursor = text.startIndex
        for range in ranges(in: text) {
            if cursor < range.lowerBound { pieces.append(Segment(text: String(text[cursor..<range.lowerBound]), isMatch: false)) }
            pieces.append(Segment(text: String(text[range]), isMatch: true))
            cursor = range.upperBound
        }
        if cursor < text.endIndex { pieces.append(Segment(text: String(text[cursor...]), isMatch: false)) }
        return pieces
    }

    /// The part of a quote to show in a three line row. When the first match sits past `visible`
    /// characters, the excerpt starts just before it so the highlight is never cut off.
    public func excerpt(of text: String, visible: Int = 70, limit: Int = 400) -> String {
        guard let first = ranges(in: text).first,
              text.distance(from: text.startIndex, to: first.upperBound) > visible
        else { return String(text.prefix(limit)) }

        let earliest = text.index(first.lowerBound, offsetBy: -min(24, visible / 2), limitedBy: text.startIndex) ?? text.startIndex
        let start = text[earliest..<first.lowerBound].firstIndex(where: \.isWhitespace).map(text.index(after:)) ?? first.lowerBound
        return "\u{2026}" + text[start...].prefix(limit)
    }
}
