import ByheartCore
import SwiftData
import UserNotifications
import XCTest
@testable import ByheartKit

/// Stands in for the one queue that iOS keeps for the whole app.
@MainActor
private final class StandInQueue: WaitingNotifications {
    var requests: [String: UNNotificationRequest] = [:]
    var refused: Set<String> = []
    private var isBusy = false

    var identifiers: Set<String> { Set(requests.keys) }
    var times: Set<[Int?]> {
        Set(requests.values.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.dateComponents }.map { [$0.hour, $0.minute] })
    }

    func waiting() async -> [String] { Array(requests.keys) }

    func add(_ request: UNNotificationRequest) async throws {
        XCTAssertFalse(isBusy, "Two changes at the same time")
        isBusy = true
        defer { isBusy = false }
        await Task.yield()
        if refused.contains(request.identifier) { throw CocoaError(.featureUnsupported) }
        requests[request.identifier] = request
    }

    func remove(_ identifiers: [String]) async {
        for identifier in identifiers { requests[identifier] = nil }
    }
}

@MainActor
final class NotificationTests: XCTestCase {
    private var container: ModelContainer!
    private var settings: UserDefaults!
    private var queue: StandInQueue!
    private var daily: DailyQuote!
    /// Seven in the morning.
    private let morning = DailyPlan.date(of: 9_000, minutes: 7 * 60)!

    override func setUp() async throws {
        container = try ByheartStore.open(.inMemory)
        for index in 0..<5 { try Library(container.mainContext).add(QuoteDraft(text: "Quote \(index)")) }
        let name = "NotificationTests"
        settings = try XCTUnwrap(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        settings.set(DailySource.library.rawValue, forKey: DailyQuote.sourceKey)
        settings.set(true, forKey: DailyQuote.notifiesKey)
        queue = StandInQueue()
        daily = DailyQuote(defaults: settings, queue: queue) {}
        daily.refresh(container.mainContext, now: morning)
    }

    private func schedule(now: Date? = nil) async {
        daily.schedule(container.mainContext, now: now ?? morning)
        await daily.notifications.finish()
    }

    /// Something else the app wants to remind the reader of.
    private func another(_ identifier: String) -> UNNotificationRequest {
        UNNotificationRequest(identifier: identifier, content: UNMutableNotificationContent(), trigger: nil)
    }

    private var allDays: Set<String> { Set((9_000..<9_000 + DailyQuote.daysAhead).map { "daily-\($0)" }) }

    func testOtherNotificationsAreLeftAlone() async {
        queue.requests = ["remind-1": another("remind-1"), "daily-8999": another("daily-8999")]
        await schedule()
        XCTAssertEqual(queue.identifiers, allDays.union(["remind-1"]), "Only its own old one goes")

        settings.set(false, forKey: DailyQuote.notifiesKey)
        await schedule()
        XCTAssertEqual(queue.identifiers, ["remind-1"], "Turned off, none of its own are left")
    }

    func testANewTimeReplacesTheOldOne() async {
        settings.set(20 * 60 + 15, forKey: DailyQuote.minutesKey)
        await schedule()
        XCTAssertEqual(queue.identifiers, allDays)
        XCTAssertEqual(queue.times, [[20, 15]])

        // At noon, to a time that has passed.
        settings.set(9 * 60, forKey: DailyQuote.minutesKey)
        await schedule(now: morning + 5 * 3_600)
        XCTAssertEqual(queue.identifiers, allDays.subtracting(["daily-9000"]), "Today's must not come at the old time")
        XCTAssertEqual(queue.times, [[9, 0]])
    }

    func testWithoutTheLibraryTheyStay() async {
        await schedule()
        daily.schedule { throw CocoaError(.fileReadUnknown) }
        await daily.notifications.finish()
        XCTAssertEqual(queue.identifiers, allDays)
    }

    func testTheLastChangeCounts() async {
        daily.schedule(container.mainContext, now: morning)
        // Some of them have been added by now.
        for _ in 0..<5 { await Task.yield() }
        settings.set(false, forKey: DailyQuote.notifiesKey)
        daily.schedule(container.mainContext, now: morning)
        await daily.notifications.finish()
        XCTAssertEqual(queue.identifiers, [])

        for minutes in [8 * 60, 9 * 60, 10 * 60] {
            settings.set(true, forKey: DailyQuote.notifiesKey)
            settings.set(minutes, forKey: DailyQuote.minutesKey)
            daily.schedule(container.mainContext, now: morning)
        }
        await daily.notifications.finish()
        XCTAssertEqual(queue.identifiers, allDays)
        XCTAssertEqual(queue.times, [[10, 0]])
    }

    func testARefusedOneIsReported() async {
        queue.refused = ["daily-9003"]
        await schedule()
        XCTAssertTrue(daily.missesNotifications)
        XCTAssertEqual(queue.identifiers, allDays.subtracting(["daily-9003"]), "The others still come")

        queue.refused = []
        await schedule()
        XCTAssertFalse(daily.missesNotifications)
        XCTAssertEqual(queue.identifiers, allDays)
    }
}
