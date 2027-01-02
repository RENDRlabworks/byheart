import XCTest
@testable import ByheartCore

final class DailyPlanTests: XCTestCase {
    private let quotes = (0..<7).map { UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0)")! }

    func testEveryQuoteGetsATurnBeforeAnyRepeats() {
        var plan = DailyPlan()
        plan.refresh(quotes: quotes, from: 100, days: 28)
        let shown = (100..<128).compactMap { plan.picks[$0] }
        XCTAssertEqual(shown.count, 28)
        for start in stride(from: 0, to: 28, by: 7) {
            XCTAssertEqual(Set(shown[start..<start + 7]), Set(quotes), "A quote was left out of round \(start / 7)")
        }
        XCTAssertNotEqual(Array(shown[0..<7]), quotes, "The order was not mixed")
    }

    /// Opened every day, once a week or on every screen, the phone must show the same thing.
    func testOpeningTheAppDoesNotChangeThePlan() {
        var once = DailyPlan(), daily = DailyPlan()
        once.refresh(quotes: quotes, from: 0, days: 30)
        for day in 0..<30 {
            daily.refresh(quotes: quotes.shuffled(), from: day, days: 30)
            daily.refresh(quotes: quotes, from: day, days: 30)
            XCTAssertEqual(daily.picks[day], once.picks[day], "Day \(day) changed")
        }
    }

    func testANewQuoteComesTomorrowAndTodayStays() {
        var plan = DailyPlan()
        for day in 0...20 { plan.refresh(quotes: quotes, from: day, days: 30) }
        let today = plan.picks[20]
        let new = UUID()
        plan.refresh(quotes: quotes + [new], from: 20, days: 30)
        XCTAssertEqual(plan.picks[20], today)
        XCTAssertEqual(plan.picks[21], new)
    }

    func testADeletedQuoteMakesWay() throws {
        var plan = DailyPlan()
        plan.refresh(quotes: quotes, from: 0, days: 30)
        let gone = try XCTUnwrap(plan.picks[0])
        plan.refresh(quotes: quotes.filter { $0 != gone }, from: 0, days: 30)
        XCTAssertNotNil(plan.picks[0])
        XCTAssertFalse(plan.picks.values.contains(gone))
        plan.refresh(quotes: [], from: 0, days: 30)
        XCTAssertEqual(plan, DailyPlan())
    }

    /// The history must not grow for ever.
    func testOldDaysAreForgotten() {
        var plan = DailyPlan()
        for day in 0..<400 { plan.refresh(quotes: quotes, from: day, days: 30) }
        XCTAssertLessThanOrEqual(plan.picks.count, 30 + quotes.count)
        XCTAssertEqual(try JSONDecoder().decode(DailyPlan.self, from: JSONEncoder().encode(plan)), plan)
    }

    func testDaysFollowTheClockOnTheWall() throws {
        for zone in ["Pacific/Auckland", "America/Los_Angeles", "Asia/Kolkata", "America/Sao_Paulo"] {
            let calendar = DailyPlan.calendar(in: try XCTUnwrap(TimeZone(identifier: zone)))
            let first = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
            let start = DailyPlan.day(of: first, in: calendar)
            // A whole year, so both changes of the clocks are in it.
            for offset in 0..<365 {
                let date = try XCTUnwrap(DailyPlan.date(of: start + offset, minutes: 8 * 60 + 30, in: calendar))
                XCTAssertEqual(DailyPlan.day(of: date, in: calendar), start + offset, zone)
                let clock = calendar.dateComponents([.hour, .minute], from: date)
                XCTAssertEqual([clock.hour, clock.minute], [8, 30], zone)
            }
        }
    }

    func testSorting() {
        let quotes = [("a", "Seneca"), ("b", ""), ("c", "\u{C9}mile Zola"), ("d", "Seneca"), ("e", "Emily Dickinson")]
        func order(_ order: QuoteOrder) -> String { order.sorted(quotes) { $0.1 }.map(\.0).joined() }
        XCTAssertEqual(order(.newest), "abcde")
        XCTAssertEqual(order(.oldest), "edcba")
        XCTAssertEqual(order(.author), "ceadb", "Accents do not matter, and no author goes last")
    }

    func testDeletedQuotesWaitThirtyDays() {
        let deleted = Date(timeIntervalSince1970: 1_700_000_000)
        func left(_ days: Double) -> Int { Trash.daysLeft(since: deleted, now: deleted + days * 86_400) }
        XCTAssertEqual([left(0), left(0.9), left(1), left(29.9), left(30), left(400)], [30, 30, 29, 1, 0, 0])
        XCTAssertEqual(left(-2), 30, "A clock set back must not delete anything early")
    }

    func testWhenToSuggestABackup() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func ago(_ days: Double) -> Date { now - days * 86_400 }
        func due(_ quotes: Int, newest: Double = 1, change: Double? = nil, export: Double? = nil, snoozed: Double? = nil) -> Bool {
            BackupReminder.isDue(
                quotes: quotes, newest: ago(newest), lastChange: change.map(ago), lastExport: export.map(ago), snoozed: snoozed.map(ago),
                now: now
            )
        }
        XCTAssertFalse(due(4))
        XCTAssertTrue(due(5))
        XCTAssertFalse(due(5, snoozed: 13))
        XCTAssertTrue(due(5, snoozed: 14))
        XCTAssertFalse(due(5, export: 29))
        XCTAssertTrue(due(5, export: 30))
        XCTAssertFalse(due(5, newest: 31, export: 30), "Nothing was added since the export")
        XCTAssertFalse(due(5, newest: 40, change: 31, export: 30), "Nothing was changed since the export")
        XCTAssertTrue(due(5, newest: 40, change: 29, export: 30), "An edit since the export is not in it")
        XCTAssertFalse(due(5, newest: 40, change: 10, export: 29), "An edit has the usual wait too")
    }
}
