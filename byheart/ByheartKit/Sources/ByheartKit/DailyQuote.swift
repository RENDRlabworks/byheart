import ByheartCore
import Foundation
import Observation
import SwiftData
import UserNotifications
import WidgetKit

/// The quote of the day, in the library, as a notification and as a widget. All of them read the same plan, so they always agree.
@MainActor
@Observable
public final class DailyQuote {
    // No dots in these names: settings screens watch them, and a dotted name is not reported when it changes.
    public static let isShownKey = "byheartDailyShown"
    public static let notifiesKey = "byheartDailyNotifies"
    public static let minutesKey = "byheartDailyMinutes"
    public static let planKey = "byheartDailyPlan"
    public static let sourceKey = "byheartDailySource"
    public static let topicsKey = "byheartDailyTopics"
    public static let pagesKey = "byheartDailyPages"
    public static let defaultMinutes = 8 * 60
    /// What a notification carries, so tapping it can open the quote.
    public nonisolated static let quoteKey = "quote"
    /// What iOS knows the widget by. Changing it would remove the widget from everyone's Home Screen.
    public nonisolated static let widgetKind = "DailyQuote"
    /// How the identifiers of its notifications start, which is all that sets them apart from other kinds.
    private static let notificationPrefix = "daily-"
    /// More than the largest widget can show.
    private static let widgetText = 700
    /// iOS keeps at most 64 waiting notifications. Opening the app fills these up again.
    static let daysAhead = 30
    #if DEBUG
    /// Lets tests have every notification turned down.
    public static var isTurnedDown = false
    #endif

    public private(set) var today: UUID?
    /// The quotes to discover. A newer collection can take its place while the app runs.
    public var catalog: Catalog
    private let defaults: UserDefaults
    private let pagesChanged: @MainActor () -> Void
    let notifications: NotificationSchedule

    public convenience init(
        defaults: UserDefaults? = nil, catalog: Catalog = Catalog(), pagesChanged: @escaping @MainActor () -> Void = DailyQuote.reloadWidget
    ) {
        self.init(defaults: defaults, catalog: catalog, queue: SystemNotifications(), pagesChanged: pagesChanged)
    }

    init(
        defaults: UserDefaults? = nil, catalog: Catalog = Catalog(), queue: any WaitingNotifications,
        pagesChanged: @escaping @MainActor () -> Void = DailyQuote.reloadWidget
    ) {
        self.defaults = defaults ?? ByheartTheme.defaults
        self.catalog = catalog
        self.pagesChanged = pagesChanged
        notifications = NotificationSchedule(prefix: Self.notificationPrefix, queue: queue)
    }

    /// Has the widget drawn again, after a change to its quotes or colours.
    public static func reloadWidget() {
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    public var source: DailySource {
        defaults.string(forKey: Self.sourceKey).flatMap(DailySource.init) ?? .new
    }

    /// Brings today's quote and the days ahead up to date with the library.
    public func refresh(_ context: ModelContext, now: Date = .now) {
        // Without an answer from the store, keep the plan there is.
        guard let quotes = try? context.fetch(Library.newestFirst) else { return }
        let day = DailyPlan.day(of: now)
        var plan = self.plan
        var pools: [[UUID]] = []
        if source != .new { pools.append(quotes.map(\.uuid)) }
        if source != .library {
            // Someone who deleted a quote from here does not need to be offered it again.
            let deleted = (try? context.fetch(Library.recentlyDeleted)) ?? []
            // Not today either. It goes to the back of the line, in case it is erased for good.
            if let pick = plan.picks[day], deleted.contains(where: { $0.uuid == pick }) { plan.pass(on: day) }
            let topics = TopicPicks(rawValue: defaults.string(forKey: Self.topicsKey) ?? "").ids
            let saved = (quotes + deleted).map { (id: $0.uuid, text: $0.text) }
            pools.append(catalog.fresh(topics: topics, saved: saved, today: plan.picks[day]).map(\.id))
        }
        plan.refresh(pools: pools, remembering: quotes.map(\.uuid) + catalog.quotes.map(\.id), from: day, days: Self.daysAhead)
        save(plan)
        leavePages(for: plan, from: day, texts: texts(quotes))
        if today != plan.picks[day] { today = plan.picks[day] }
    }

    /// Writes out the coming quotes for the widget.
    private func leavePages(for plan: DailyPlan, from day: Int, texts: [UUID: DailyPage]) {
        let pages = DailyPages(firstDay: day, pages: (day..<day + Self.daysAhead).compactMap { plan.picks[$0].flatMap { texts[$0] } }.map {
            DailyPage(id: $0.id, text: String($0.text.prefix(Self.widgetText)), author: $0.author, source: $0.source)
        })
        guard pages != DailyPages.saved(in: defaults), let data = try? JSONEncoder().encode(pages) else { return }
        defaults.set(data, forKey: Self.pagesKey)
        pagesChanged()
    }

    /// Everything that can be a quote of the day. A saved quote may have been edited, so it comes before the original.
    private func texts(_ quotes: [Quote]) -> [UUID: DailyPage] {
        let saved = quotes.map { DailyPage(id: $0.uuid, text: $0.text, author: $0.author, source: $0.source) }
        let new = catalog.quotes.map { DailyPage(id: $0.id, text: $0.text, author: $0.author, source: $0.source) }
        return Dictionary((saved + new).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Swaps today's quote for another.
    public func showAnother(_ context: ModelContext, now: Date = .now) {
        var plan = self.plan
        plan.pass(on: DailyPlan.day(of: now))
        save(plan)
        refresh(context, now: now)
    }

    /// Whether iOS turned down some of the coming notifications.
    public var missesNotifications: Bool { notifications.isIncomplete }

    /// Replaces its own waiting notifications, so edits, deletions and a new time all take effect.
    public func schedule(_ context: ModelContext, now: Date = .now) {
        schedule { try requests(context, now: now) }
    }

    /// Without an answer from the store, keeps what is waiting.
    func schedule(_ requests: () throws -> [UNNotificationRequest]) {
        guard let wanted = try? requests() else { return }
        notifications.replace(with: wanted)
    }

    func requests(_ context: ModelContext, now: Date) throws -> [UNNotificationRequest] {
        guard defaults.bool(forKey: Self.notifiesKey) else { return [] }
        let texts = texts(try context.fetch(Library.newestFirst))
        let minutes = defaults.object(forKey: Self.minutesKey) as? Int ?? Self.defaultMinutes
        let calendar = DailyPlan.calendar()
        return plan.picks.sorted { $0.key < $1.key }.compactMap { day, id in
            guard let page = texts[id], let date = DailyPlan.date(of: day, minutes: minutes, in: calendar), date > now else { return nil }
            let content = UNMutableNotificationContent()
            content.title = "Quote of the day"
            content.body = QuoteDraft(text: page.text, author: page.author).shareText
            content.sound = .default
            content.userInfo = [Self.quoteKey: id.uuidString]
            let moment = calendar.dateComponents([.calendar, .year, .month, .day, .hour, .minute], from: date)
            return UNNotificationRequest(
                identifier: Self.notificationPrefix + "\(day)", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
            )
        }
    }

    private func save(_ plan: DailyPlan) {
        if let data = try? JSONEncoder().encode(plan) { defaults.set(data, forKey: Self.planKey) }
    }

    private var plan: DailyPlan {
        defaults.data(forKey: Self.planKey).flatMap { try? JSONDecoder().decode(DailyPlan.self, from: $0) } ?? DailyPlan()
    }

    /// Shows the system's question the first time, and answers for itself after that.
    public nonisolated static func askToNotify() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

public extension DailyPages {
    /// What the app left for the widget. Nil before the app was opened for the first time.
    @MainActor static func saved(in defaults: UserDefaults = ByheartTheme.defaults) -> DailyPages? {
        defaults.data(forKey: DailyQuote.pagesKey).flatMap { try? JSONDecoder().decode(DailyPages.self, from: $0) }
    }
}
