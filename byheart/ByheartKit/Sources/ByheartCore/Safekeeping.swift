import Foundation

/// Deleted quotes wait here for a while before they are gone for good.
public enum Trash {
    public static let days = 30

    /// Counts down from 30. Zero means the wait is over.
    public static func daysLeft(since deleted: Date, now: Date = Date()) -> Int {
        let passed = Int(now.timeIntervalSince(deleted) / 86_400)
        return min(days, max(0, days - passed))
    }
}

/// When to suggest an export. Only worth doing while the quotes are nowhere but on this phone.
public enum BackupReminder {
    public static let lastExportKey = "byheartLastExport"
    /// When something last changed that an export would hold.
    public static let lastChangeKey = "byheartLastChange"
    public static let snoozedKey = "byheartBackupSnoozed"
    static let enoughQuotes = 5
    static let exportLasts: TimeInterval = 30 * 86_400
    static let snoozeLasts: TimeInterval = 14 * 86_400

    /// `newest` is when the latest quote was added. Until the first change after an update, nothing else is known.
    public static func isChanged(since export: Date, newest: Date?, lastChange: Date?) -> Bool {
        max(newest ?? .distantPast, lastChange ?? .distantPast) > export
    }

    /// Nothing changed since the last export means nothing to lose.
    public static func isDue(
        quotes: Int, newest: Date?, lastChange: Date?, lastExport: Date?, snoozed: Date?, now: Date = Date()
    ) -> Bool {
        guard quotes >= enoughQuotes else { return false }
        if let snoozed, now.timeIntervalSince(snoozed) < snoozeLasts { return false }
        guard let lastExport else { return true }
        return now.timeIntervalSince(lastExport) >= exportLasts && isChanged(since: lastExport, newest: newest, lastChange: lastChange)
    }
}
