import XCTest
@testable import ByheartCore

final class SearchTests: XCTestCase {
    private func matches(
        _ typed: String, text: String = "", author: String = "", source: String = "", page: String = "", note: String = "", tags: [String] = []
    ) -> Bool {
        SearchQuery(typed).matches(SearchText(text: text, author: author, source: source, page: page, note: note, tags: tags))
    }

    private func marked(_ typed: String, _ text: String) -> [String] {
        SearchQuery(typed).segments(in: text).filter(\.isMatch).map(\.text)
    }

    func testFindsEveryField() {
        XCTAssertTrue(matches("river", text: "No man steps in the same river twice"))
        XCTAssertTrue(matches("heracl", author: "Heraclitus"))
        XCTAssertTrue(matches("fragm", source: "Fragments"))
        XCTAssertTrue(matches("change", tags: ["change"]))
        XCTAssertFalse(matches("ocean", text: "river", author: "Heraclitus", source: "Fragments", tags: ["change"]))
    }

    func testFindsWordsInTheNote() {
        let note = "Read this for the Toast at Cl\u{E9}mence\u{2019}s wedding"
        for typed in ["toast", "TOAST", "clemence's", "wedding toast", "toast austen", "austen toast"] {
            XCTAssertTrue(matches(typed, author: "Jane Austen", note: note), typed)
        }
        XCTAssertFalse(matches("toast woolf", author: "Jane Austen", note: note))
    }

    func testFindsAPageByItsWholeNumber() {
        for typed in ["42", "p. 42", "p.42", "p42", "P 42", "pg. 42", "pp. 42", "page 42", "Page\u{A0}42", "austen page 42", "page 42 austen"] {
            XCTAssertTrue(matches(typed, author: "Jane Austen", page: "42"), typed)
        }
        for typed in ["4", "2", "142", "420", "p. 4", "page 4", "page 420", "page", "page 42 woolf", "woolf 42"] {
            XCTAssertFalse(matches(typed, author: "Jane Austen", page: "42"), typed)
        }
    }

    func testFindsPagesThatAreMoreThanANumber() {
        let found = [
            "Chapter 2": ["chapter 2", "chap", "2", "page 2"], "V.20": ["v.20", "20"], "xii": ["xii", "page xii"], "p. 42": ["page 42", "42"],
            "42\u{2013}45": ["42", "45", "42-45", "pp. 42\u{2013}45"],
        ]
        for (page, searches) in found {
            for typed in searches { XCTAssertTrue(matches(typed, page: page), "\(typed) did not find \(page)") }
        }
        for (typed, page) in [("chapter 2", "Chapter 20"), ("v.2", "V.20"), ("2", "V.20"), ("5", "42\u{2013}45")] {
            XCTAssertFalse(matches(typed, page: page), "\(typed) found \(page)")
        }
    }

    func testAPageInTheWordsIsFoundLikeAnyOther() {
        XCTAssertTrue(matches("page 42", text: "He tore page 42 out of the book"))
        XCTAssertTrue(matches("p. 42", note: "See also p. 42"))
        XCTAssertTrue(matches("page turner", note: "A real page turner"))
        XCTAssertTrue(matches("98", source: "1984"))
        XCTAssertEqual(marked("p 42", "He put page 42 back"), ["42"])
        XCTAssertEqual(marked("page turner", "A real page turner"), ["page", "turner"])
        XCTAssertEqual(marked("p53", "The gene p53"), ["p53"])
        XCTAssertEqual(marked("p.42", "42"), ["42"])
    }

    func testKnowsWhatTheListCannotShow() {
        let page = "18", note = "Virginia\u{2019}s best line on dinner, and everyone laughed when I read it out. Good for my toast at the wedding."
        let text = SearchText(
            text: "One cannot think well if one has not dined well", author: "Virginia Woolf", source: "A Room of One\u{2019}s Own",
            page: page, note: note, tags: ["life"]
        )
        func hidden(_ typed: String) -> [[String]] {
            let query = SearchQuery(typed), hidden = query.hidden(in: text)
            XCTAssertTrue(query.matches(text), typed)
            return [(hidden.page, page), (hidden.note, note)].map { query, text in query.segments(in: text).filter(\.isMatch).map(\.text) }
        }
        // The list shows these words, even when they are in the note as well.
        for typed in ["", "dined", "virginia own life"] { XCTAssertEqual(hidden(typed), [[], []], typed) }
        for typed in ["toast", "TOAST", "woolf toast", "toast dined life"] { XCTAssertEqual(hidden(typed), [[], ["toast"]], typed) }
        for typed in ["18", "p. 18", "p.18", "page 18", "woolf 18"] { XCTAssertEqual(hidden(typed), [["18"], []], typed) }
        XCTAssertEqual(hidden("page 18 toast wedding"), [["18"], ["toast", "wedding"]])

        // What is shown of the note has the word that is nowhere else, not the first one that is anywhere.
        XCTAssertTrue(SearchQuery("virginia toast").excerpt(of: note, visible: 30).hasPrefix("Virginia"))
        XCTAssertEqual(SearchQuery("virginia toast").hidden(in: text).note.excerpt(of: note, visible: 30), "\u{2026}Good for my toast at the wedding.")
    }

    func testIgnoresCaseAccentsAndCurlyPunctuation() {
        XCTAssertTrue(matches("CAMUS", author: "Albert Camus"))
        XCTAssertTrue(matches("etranger", source: "L\u{2019}\u{00C9}tranger"))
        XCTAssertTrue(matches("\u{00E9}tranger", source: "L'Etranger"))
        XCTAssertTrue(matches("don't", text: "don\u{2019}t panic"))
        XCTAssertTrue(matches("don\u{2019}t", text: "don't panic"))
        XCTAssertTrue(matches("cafe", text: "cafe\u{301}"))
    }

    func testEveryWordMustMatchButInAnyFieldAndOrder() {
        XCTAssertTrue(matches("time seneca", text: "It is not that we have a short time to live", author: "Seneca"))
        XCTAssertFalse(matches("time plato", text: "It is not that we have a short time to live", author: "Seneca"))
    }

    func testFieldsDoNotRunTogether() {
        XCTAssertFalse(matches("endseneca", text: "the end", author: "Seneca"))
    }

    func testBlankSearchMatchesEverything() {
        XCTAssertTrue(SearchQuery("  \n ").isEmpty)
        XCTAssertTrue(matches("   ", text: "anything"))
        XCTAssertEqual(marked(" ", "anything"), [])
    }

    func testHighlightsTheOriginalSpelling() {
        XCTAssertEqual(marked("etranger", "L\u{2019}\u{00C9}tranger, \u{00E9}tranger"), ["\u{00C9}tranger", "\u{00E9}tranger"])
        XCTAssertEqual(marked("don't", "\u{201C}Don\u{2019}t\u{201D} he said"), ["Don\u{2019}t"])
        XCTAssertEqual(marked("cafe", "a cafe\u{301} here"), ["cafe\u{301}"])
        XCTAssertEqual(marked("quiet", "\u{1F30A}\u{1F30A} the quiet sea"), ["quiet"])
    }

    func testOverlappingWordsMerge() {
        XCTAssertEqual(marked("cour rage", "Courage"), ["Courage"])
        XCTAssertEqual(marked("a an", "banana"), ["anana"])
    }

    func testSegmentsRebuildTheText() {
        let text = "Caf\u{00E9} society\u{2014}na\u{00EF}ve \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} and \u{201C}proud\u{201D}"
        for typed in ["cafe", "naive proud", "e", "zzz", "-", ""] {
            XCTAssertEqual(SearchQuery(typed).segments(in: text).map(\.text).joined(), text)
        }
    }

    func testExcerptKeepsEarlyMatchesInPlace() {
        XCTAssertEqual(SearchQuery("river").excerpt(of: "the same river twice"), "the same river twice")
        XCTAssertEqual(SearchQuery("").excerpt(of: "the same river twice"), "the same river twice")
        XCTAssertEqual(SearchQuery("zzz").excerpt(of: "the same river twice"), "the same river twice")
    }

    func testExcerptBringsLateMatchesIntoView() {
        let text = String(repeating: "filler words here ", count: 40) + "and finally the lighthouse appeared"
        let excerpt = SearchQuery("lighthouse").excerpt(of: text)
        XCTAssertTrue(excerpt.hasPrefix("\u{2026}"))
        XCTAssertFalse(excerpt.hasPrefix("\u{2026} "))
        let position = excerpt.distance(from: excerpt.startIndex, to: excerpt.range(of: "lighthouse")!.lowerBound)
        XCTAssertLessThan(position, 30)
    }

    func testExcerptSurvivesOneVeryLongWord() {
        let text = String(repeating: "a", count: 300) + "needle"
        XCTAssertEqual(SearchQuery("needle").excerpt(of: text), "\u{2026}needle")
    }

    /// Anything the list filter accepts because of its text must also have something to highlight.
    func testFilterAndHighlightAgree() {
        let samples = ["Stra\u{00DF}e", "\u{0130}stanbul", "\u{FF28}\u{FF45}\u{FF4C}\u{FF4C}\u{FF4F}", "na\u{00EF}ve", "\u{0395}\u{03BB}\u{03BB}\u{03AC}\u{03B4}\u{03B1}", "e\u{301}t\u{E9}", "\u{D55C}\u{AE00}", "\u{65E5}\u{672C}\u{8A9E}"]
        let searches = ["strasse", "stra\u{00DF}e", "istanbul", "hello", "naive", "\u{03B5}\u{03BB}\u{03BB}\u{03B1}\u{03B4}\u{03B1}", "ete", "\u{D55C}", "\u{672C}"]
        for sample in samples {
            for typed in searches where matches(typed, text: sample) {
                XCTAssertFalse(marked(typed, sample).isEmpty, "\(typed) found \(sample) without a highlight")
            }
        }
        XCTAssertTrue(matches("istanbul", text: "\u{0130}stanbul"))
        XCTAssertTrue(matches("hello", text: "\u{FF28}\u{FF45}\u{FF4C}\u{FF4C}\u{FF4F}"))
    }

    func testTextWithoutAccentsIsFoldedTheSameTheShortWay() {
        let plain = String(String.UnicodeScalarView((0..<128).compactMap(Unicode.Scalar.init)))
        XCTAssertEqual(TextFold.fold(plain), plain.folding(options: TextFold.options, locale: nil).precomposedStringWithCanonicalMapping)
    }

    func testTenThousandQuotesWithLongNotesFilterWithinAFrameOrTwo() {
        let words = "the unexamined life is not worth living and we suffer more in imagination than reality".split(separator: " ")
        func some(_ count: Int) -> [String] {
            words.indices.map { index in (0..<count).map { String(words[(index + $0 * 3) % words.count]) }.joined(separator: " ") }
        }
        let texts = some(50), notes = some(200)
        var start = Date()
        let library = (0..<10_000).map { index in
            SearchText(text: texts[index % words.count], author: "Author", source: "Source", page: "\(index)", note: notes[index % words.count], tags: ["life"])
        }
        print("10,000 quotes read in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        start = Date()
        let query = SearchQuery("imagin page 9999")
        XCTAssertEqual(library.filter(query.matches).count, 1)
        let elapsed = Date().timeIntervalSince(start)
        print("10,000 quotes filtered in \(Int(elapsed * 1000)) ms")
        XCTAssertLessThan(elapsed, 0.5)
    }
}
