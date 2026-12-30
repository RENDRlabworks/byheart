import Foundation

/// Which quote belongs to which day. Every quote gets a turn before any comes round again,
/// and a day keeps its quote however much the library changes.
public struct DailyPlan: Codable, Equatable, Sendable {
    /// Day number to quote. Past days stay, once per quote, to know who has waited longest.
    public private(set) var picks: [Int: UUID]

    public init(picks: [Int: UUID] = [:]) {
        self.picks = picks
    }

    /// Fills `days` days starting with `today`. Later days are chosen afresh each time,
    /// so a quote saved now can turn up tomorrow.
    public mutating func refresh(quotes: [UUID], from today: Int, days: Int) {
        let known = Set(quotes)
        var fixed = picks.filter { $0.key <= today && known.contains($0.value) }
        var lastTurn: [UUID: Int] = [:]
        for (day, id) in fixed { lastTurn[id] = max(day, lastTurn[id] ?? day) }
        fixed = fixed.filter { $0.key == today || lastTurn[$0.value] == $0.key }

        for day in today..<(today + max(1, days)) where fixed[day] == nil {
            let next = known.min { first, second in
                let turns = (lastTurn[first] ?? .min, lastTurn[second] ?? .min)
                return turns.0 == turns.1 ? Self.shuffle(first, day) < Self.shuffle(second, day) : turns.0 < turns.1
            }
            guard let next else { break }
            fixed[day] = next
            lastTurn[next] = day
        }
        picks = fixed
    }

    /// Mixes the order without leaving it to chance, so the same library always gets the same plan.
    private static func shuffle(_ id: UUID, _ day: Int) -> UInt64 {
        "\(id.uuidString)\(day)".utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    // MARK: Days

    /// Always Gregorian, so changing the phone's calendar does not renumber the days.
    public static func calendar(in zone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// Whole days since the start of 2001 where the reader is.
    public static func day(of date: Date, in calendar: Calendar = calendar()) -> Int {
        calendar.dateComponents([.day], from: start(in: calendar), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// The moment `minutes` after midnight on that day, by the clock on the wall.
    public static func date(of day: Int, minutes: Int, in calendar: Calendar = calendar()) -> Date? {
        calendar.date(byAdding: .day, value: day, to: start(in: calendar))
            .flatMap { calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: $0) }
    }

    private static func start(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? Date(timeIntervalSinceReferenceDate: 0)
    }
}
