import Foundation

/// Makes text comparable without caring about case, accents or curly punctuation.
public enum TextFold {
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// Swaps curly quotes, long dashes and non-breaking spaces for their plain keyboard versions.
    /// Every swap is one UTF-16 unit for one, so offsets into the result also fit the original.
    public static func straighten(_ string: String) -> String {
        guard string.unicodeScalars.contains(where: { plainVersion(of: $0) != nil }) else { return string }
        var scalars = String.UnicodeScalarView()
        for scalar in string.unicodeScalars { scalars.append(plainVersion(of: scalar) ?? scalar) }
        return String(scalars)
    }

    public static func fold(_ string: String) -> String {
        let straight = straighten(string)
        // Without accents only the capitals have to go, which is many times faster.
        if straight.utf8.allSatisfy({ $0 < 0x80 }) { return straight.lowercased() }
        return straight
            .folding(options: options, locale: nil)
            .precomposedStringWithCanonicalMapping
    }

    /// Two quotes with the same key are the same quote, whatever their punctuation or spacing.
    public static func duplicateKey(_ text: String) -> String {
        let key = String(String.UnicodeScalarView(fold(text).unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
        return key.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : key
    }

    /// Joins every run of spaces and line breaks into one space.
    public static func singleLine(_ string: String) -> String {
        string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Everything that needs a swap comes from the non-breaking space up, so most letters skip the lookup.
    private static func plainVersion(of scalar: Unicode.Scalar) -> Unicode.Scalar? {
        scalar.value < 0xA0 ? nil : plain[scalar]
    }

    private static let plain: [Unicode.Scalar: Unicode.Scalar] = {
        var map: [Unicode.Scalar: Unicode.Scalar] = ["\u{00A0}": " ", "\u{202F}": " "]
        for scalar in "\u{2018}\u{2019}\u{201A}\u{201B}\u{2032}".unicodeScalars { map[scalar] = "'" }
        for scalar in "\u{201C}\u{201D}\u{201E}\u{201F}\u{2033}".unicodeScalars { map[scalar] = "\"" }
        for scalar in "\u{2010}\u{2011}\u{2012}\u{2013}\u{2014}\u{2015}".unicodeScalars { map[scalar] = "-" }
        return map
    }()
}
