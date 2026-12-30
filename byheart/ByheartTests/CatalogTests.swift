import XCTest
@testable import ByheartCore

final class CatalogTests: XCTestCase {
    private func id(_ number: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))! }

    private var catalog: Catalog {
        Catalog(version: 1, topics: [.init(id: "time", name: "Time"), .init(id: "work", name: "Work")], quotes: [
            CatalogQuote(id: id(1), text: "Simplify, simplify.", author: "Thoreau", topics: ["time"]),
            CatalogQuote(id: id(2), text: "Begin at once to live.", author: "Seneca", topics: ["time", "work"]),
            CatalogQuote(id: id(3), text: "Well begun is half done.", author: "Aristotle", topics: ["work"]),
        ])
    }

    func testOnlyWhatIsNewAndWanted() {
        func fresh(_ topics: Set<String> = [], saved: [(UUID, String)] = [], today: Int = 0) -> [Int] {
            catalog.fresh(topics: topics, saved: saved.map { (id: $0.0, text: $0.1) }, today: id(today))
                .map { quote in (1...3).first { id($0) == quote.id }! }
        }
        XCTAssertEqual(fresh(), [1, 2, 3])
        XCTAssertEqual(fresh(["work"]), [2, 3])
        XCTAssertEqual(fresh(["time", "work"]), [1, 2, 3])
        XCTAssertEqual(fresh(["gone"]), [1, 2, 3], "A topic that was removed must not leave nothing")
        XCTAssertEqual(fresh(saved: [(UUID(), "simplify simplify")]), [2, 3], "Typed in by hand before")
        XCTAssertEqual(fresh(saved: [(id(2), "Changed since")]), [1, 3], "Added before")
        XCTAssertEqual(fresh(saved: [(id(2), "Changed since")], today: 2), [1, 2, 3], "Added today, so it stays for today")
        XCTAssertEqual(catalog.topicNames(of: catalog.quotes[1]), ["Time", "Work"])
    }

    func testPicksSurviveSettings() {
        XCTAssertEqual(TopicPicks(rawValue: ""), TopicPicks())
        XCTAssertEqual(TopicPicks(rawValue: TopicPicks(["b", "a"]).rawValue).ids, ["a", "b"])
    }

    func testABrokenDownloadIsRefused() throws {
        let good = try JSONEncoder().encode(catalog)
        XCTAssertEqual(Catalog(good), catalog)
        XCTAssertNil(Catalog(good.dropLast(20)))
        XCTAssertNil(Catalog(Data("<html>404</html>".utf8)))
        XCTAssertNil(Catalog(try JSONEncoder().encode(Catalog(version: 9))), "Empty")
        let text = String(decoding: good, as: UTF8.self)
        XCTAssertNil(Catalog(Data(text.replacingOccurrences(of: "\"format\":1", with: "\"format\":2").utf8)), "From a later app")
        let stray = CatalogQuote(id: id(4), text: "Lost", author: "Ann", topics: ["nowhere"])
        XCTAssertNil(Catalog(try JSONEncoder().encode(Catalog(version: 2, topics: catalog.topics, quotes: [stray]))))
    }

    /// The file in the repository is also what phones download, so a mistake in it would reach everyone.
    func testTheShippedCollection() throws {
        let file = URL(filePath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ByheartKit/Sources/ByheartKit/Resources/quotes.json")
        let shipped = try XCTUnwrap(Catalog(Data(contentsOf: file)), "The app would refuse this file")
        XCTAssertGreaterThanOrEqual(shipped.quotes.count, 200)
        XCTAssertEqual(Set(shipped.quotes.map { TextFold.duplicateKey($0.text) }).count, shipped.quotes.count, "A quote is in there twice")
        for topic in shipped.topics {
            XCTAssertGreaterThanOrEqual(shipped.quotes.filter { $0.topics.contains(topic.id) }.count, 12, topic.name)
        }
        for quote in shipped.quotes {
            XCTAssertFalse(quote.source.isEmpty, quote.text)
            XCTAssertNil(quote.text.rangeOfCharacter(from: CharacterSet(charactersIn: "\u{2013}\u{2014}'\"")), quote.text)
            XCTAssertEqual(quote.text, quote.text.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertTrue(".!?”)".contains(quote.text.last!), quote.text)
        }
    }

    // MARK: Picking

    func testTwoSourcesTakeTurns() {
        let mine = (10..<13).map(id), new = (20..<60).map(id)
        var plan = DailyPlan()
        plan.refresh(pools: [mine, new], from: 100, days: 30)
        for day in 100..<130 { XCTAssertEqual(mine.contains(plan.picks[day]!), day % 2 == 0, "Day \(day)") }
        XCTAssertEqual(Set(plan.picks.values.filter(new.contains)).count, 15, "No repeats while there are others")
        plan.refresh(pools: [[], new], from: 130, days: 30)
        XCTAssertTrue((130..<160).allSatisfy { new.contains(plan.picks[$0]!) }, "An empty library leaves no gaps")
    }

    func testAnotherQuoteEachTimeUntilAllHaveComeRound() {
        let quotes = (0..<6).map(id)
        var plan = DailyPlan(), shown: [UUID] = []
        plan.refresh(quotes: quotes, from: 50, days: 30)
        for _ in 0..<18 {
            shown.append(plan.picks[50]!)
            plan.pass(on: 50)
            plan.refresh(quotes: quotes, from: 50, days: 30)
        }
        for round in 0..<3 { XCTAssertEqual(Set(shown[round * 6..<round * 6 + 6]), Set(quotes), "Round \(round)") }
        XCTAssertEqual(try JSONDecoder().decode(DailyPlan.self, from: JSONEncoder().encode(plan)), plan)
    }

    func testAPassedQuoteDoesNotComeStraightBack() {
        let quotes = (0..<10).map(id)
        var plan = DailyPlan()
        plan.refresh(quotes: quotes, from: 50, days: 30)
        let passed = plan.picks[50]!
        plan.pass(on: 50)
        // Even the quote that took its place has another turn first.
        for day in 50..<60 {
            plan.refresh(quotes: quotes, from: day, days: 30)
            XCTAssertNotEqual(plan.picks[day], passed, "Day \(day)")
        }
        plan.refresh(quotes: quotes, from: 60, days: 30)
        XCTAssertEqual(plan.picks[60], passed)
    }

    /// Switching topics and back must not start over with quotes from last week.
    func testOtherTopicsDoNotForget() {
        let work = (0..<10).map(id), time = (10..<20).map(id)
        var plan = DailyPlan()
        for day in 0..<5 { plan.refresh(pools: [work], remembering: time, from: day, days: 30) }
        let seen = Set((0..<5).map { plan.picks[$0]! })
        for day in 5..<8 { plan.refresh(pools: [time], remembering: work, from: day, days: 30) }
        XCTAssertTrue((5..<8).allSatisfy { time.contains(plan.picks[$0]!) })
        plan.refresh(pools: [work], remembering: time, from: 8, days: 5)
        XCTAssertTrue(seen.isDisjoint(with: (8..<13).map { plan.picks[$0]! }))
    }

    /// Nobody chose today's quote, so other topics change it at once.
    func testNewTopicsStartToday() {
        var plan = DailyPlan()
        plan.refresh(pools: [[id(1)]], remembering: [id(2)], from: 5, days: 3)
        XCTAssertEqual(plan.picks[5], id(1))
        plan.refresh(pools: [[id(2)]], remembering: [id(1)], from: 5, days: 3)
        XCTAssertEqual(plan.picks[5], id(2))
    }
}
