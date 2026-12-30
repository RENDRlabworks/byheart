import ByheartCore
import Foundation
import Observation
import SwiftData
import UserNotifications

/// The quote of the day, in the library and as a notification. Both read the same plan, so they always agree.
@MainActor
@Observable
public final class DailyQuote {
    // No dots in these names: settings screens watch them, and a dotted name is not reported when it changes.
    public static let isShownKey = "byheartDailyShown"
    public static let notifiesKey = "byheartDailyNotifies"
    public static let minutesKey = "byheartDailyMinutes"
    public static let planKey = "byheartDailyPlan"
    public static let defaultMinutes = 8 * 60
    /// What a notification carries, so tapping it can open the quote.
    public nonisolated static let quoteKey = "quote"
    /// iOS keeps at most 64 waiting notifications. Opening the app fills these up again.
    static let daysAhead = 30

    public private(set) var today: UUID?
    private let defaults: UserDefaults

    public init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? ByheartTheme.defaults
    }

    /// Brings today's quote and the days ahead up to date with the library.
    public func refresh(_ context: ModelContext, now: Date = .now) {
        // Without an answer from the store, keep the plan there is.
        guard let quotes = try? context.fetch(Library.newestFirst) else { return }
        let day = DailyPlan.day(of: now)
        var plan = self.plan
        plan.refresh(quotes: quotes.map(\.uuid), from: day, days: Self.daysAhead)
        if let data = try? JSONEncoder().encode(plan) { defaults.set(data, forKey: Self.planKey) }
        if today != plan.picks[day] { today = plan.picks[day] }
    }

    /// Replaces every waiting notification, so edits, deletions and a new time all take effect.
    public func schedule(_ context: ModelContext, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for request in requests(context, now: now) { center.add(request) }
    }

    func requests(_ context: ModelContext, now: Date) -> [UNNotificationRequest] {
        guard defaults.bool(forKey: Self.notifiesKey), let quotes = try? context.fetch(Library.newestFirst) else { return [] }
        let byID = Dictionary(quotes.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        let minutes = defaults.object(forKey: Self.minutesKey) as? Int ?? Self.defaultMinutes
        let calendar = DailyPlan.calendar()
        return plan.picks.sorted { $0.key < $1.key }.compactMap { day, id in
            guard let quote = byID[id], let date = DailyPlan.date(of: day, minutes: minutes, in: calendar), date > now else { return nil }
            let content = UNMutableNotificationContent()
            content.title = "Quote of the day"
            content.body = QuoteDraft(text: quote.text, author: quote.author).shareText
            content.sound = .default
            content.userInfo = [Self.quoteKey: id.uuidString]
            let moment = calendar.dateComponents([.calendar, .year, .month, .day, .hour, .minute], from: date)
            return UNNotificationRequest(
                identifier: "daily-\(day)", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
            )
        }
    }

    private var plan: DailyPlan {
        defaults.data(forKey: Self.planKey).flatMap { try? JSONDecoder().decode(DailyPlan.self, from: $0) } ?? DailyPlan()
    }

    /// Shows the system's question the first time, and answers for itself after that.
    public nonisolated static func askToNotify() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}
