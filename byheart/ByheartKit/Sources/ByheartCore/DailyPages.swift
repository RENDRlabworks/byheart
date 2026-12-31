import Foundation

/// A quote of the day written out in full.
public struct DailyPage: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let text: String
    public let author: String
    public let source: String

    public init(id: UUID, text: String, author: String = "", source: String = "") {
        self.id = id
        self.text = text
        self.author = author
        self.source = source
    }

    /// Opens this quote in the app.
    public var link: URL { URL(string: "byheart://quote/\(id.uuidString)")! }

    /// The quote that such a link opens.
    public static func id(in link: URL) -> UUID? {
        guard link.scheme == "byheart", link.host() == "quote" else { return nil }
        return UUID(uuidString: link.lastPathComponent)
    }
}

/// The quotes of the coming days in full. The app leaves them for the widget, which cannot open the library itself:
/// iOS stops an extension that still holds a shared database when it goes to sleep.
public struct DailyPages: Codable, Equatable, Sendable {
    public let firstDay: Int
    /// One for each day, starting with `firstDay`.
    public let pages: [DailyPage]

    public init(firstDay: Int, pages: [DailyPage]) {
        self.firstDay = firstDay
        self.pages = pages
    }

    /// After the last page they start over, so the widget still changes every day when nobody opens the app for months.
    public func page(on day: Int) -> DailyPage? {
        guard !pages.isEmpty else { return nil }
        let place = (day - firstDay) % pages.count
        return pages[place < 0 ? place + pages.count : place]
    }

    /// The page for now, and those that replace it at the next midnights.
    public func turns(from now: Date, count: Int, in calendar: Calendar = DailyPlan.calendar()) -> [(date: Date, page: DailyPage?)] {
        let today = DailyPlan.day(of: now, in: calendar)
        return [(now, page(on: today))] + (1..<max(1, count)).compactMap { ahead in
            DailyPlan.date(of: today + ahead, minutes: 0, in: calendar).map { ($0, page(on: today + ahead)) }
        }
    }
}
