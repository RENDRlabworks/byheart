import XCTest
@testable import ByheartCore

final class DailyPagesTests: XCTestCase {
    private let pages = DailyPages(firstDay: 100, pages: (0..<4).map { DailyPage(id: UUID(), text: "Quote \($0)") })

    private func text(on day: Int) -> String? { pages.page(on: day)?.text }

    func testEveryDayHasItsPage() {
        XCTAssertEqual((100..<104).map(text), ["Quote 0", "Quote 1", "Quote 2", "Quote 3"])
    }

    func testThePagesStartOverWhenTheAppStaysClosed() {
        XCTAssertEqual((104..<109).map(text), ["Quote 0", "Quote 1", "Quote 2", "Quote 3", "Quote 0"])
        // Flying west can take the reader back to the day before.
        XCTAssertEqual(text(on: 99), "Quote 3")
        XCTAssertEqual(text(on: 96), "Quote 0")
        XCTAssertNil(DailyPages(firstDay: 100, pages: []).page(on: 100))
    }

    func testPagesTurnAtMidnight() throws {
        let calendar = DailyPlan.calendar(in: try XCTUnwrap(TimeZone(identifier: "America/New_York")))
        // The clocks go back in the night after this one.
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 21, minute: 40)))
        let today = DailyPlan.day(of: evening, in: calendar)
        let pages = DailyPages(firstDay: today, pages: self.pages.pages)
        let turns = pages.turns(from: evening, count: 3, in: calendar)
        XCTAssertEqual(turns.map { $0.page?.text }, ["Quote 0", "Quote 1", "Quote 2"])
        XCTAssertEqual(turns[0].date, evening)
        for (turn, day) in zip(turns.dropFirst(), [1, 2]) {
            let parts = calendar.dateComponents([.month, .day, .hour, .minute, .second], from: turn.date)
            XCTAssertEqual(parts, DateComponents(month: 11, day: day, hour: 0, minute: 0, second: 0))
        }
        XCTAssertEqual(pages.turns(from: evening, count: 1, in: calendar).count, 1)
        XCTAssertEqual(DailyPages(firstDay: today, pages: []).turns(from: evening, count: 2, in: calendar).map(\.page), [nil, nil])
    }

    func testALinkLeadsBackToItsQuote() throws {
        let page = pages.pages[0]
        XCTAssertEqual(DailyPage.id(in: page.link), page.id)
        for other in ["byheart://quote/", "byheart://quote/nonsense", "byheart://tag/\(page.id)", "https://quote/\(page.id)"] {
            XCTAssertNil(DailyPage.id(in: try XCTUnwrap(URL(string: other))), other)
        }
    }

    func testPagesCanBeStored() throws {
        XCTAssertEqual(try JSONDecoder().decode(DailyPages.self, from: JSONEncoder().encode(pages)), pages)
    }
}
