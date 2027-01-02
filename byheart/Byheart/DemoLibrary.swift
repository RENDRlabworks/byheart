#if DEBUG
import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI

/// Sample quotes in memory, for UI tests and screenshots. Launch with `-demo` or `-demo-empty`,
/// add `-demo-backup-due` to see the reminder, `-demo-backup-old` for a last export long ago and nothing changed since,
/// `-demo-new` for a quote of the day that is not in the library,
/// `-demo-long` for a ninth quote that is too long for a square picture, and `-demo-refusing` to have
/// every other save turned down, so each change fails once and works when it is tried again. That also
/// turns down every notification. `-demo-full` acts as if the iPhone had no room left to open the library.
/// `-demo-unfinished` starts with something left in every form: a new quote, two from the share sheet, and an edit
/// of a quote that changed since. `-demo-resumed` starts with what the launch before left.
/// `-demo-import` imports a file with one more quote and some other details, without opening Files to pick it.
enum DemoLibrary {
    static var isRequested: Bool { !Set(["-demo", "-demo-empty"]).isDisjoint(with: arguments) }
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    @MainActor
    static func open() throws -> ModelContainer {
        let container = try arguments.contains("-demo-refusing") ? onDisk() : ByheartStore.open(.inMemory)
        resetSettings()
        try resetDrafts()
        if arguments.contains("-demo-full") { throw CocoaError(.fileWriteOutOfSpace) }
        guard arguments.contains("-demo") else { return container }
        let library = Library(container.mainContext)
        let quotes = (arguments.contains("-demo-long") ? [long] : []) + Self.quotes
        for (index, draft) in quotes.reversed().enumerated() {
            let quote = try library.add(draft, id: id(of: index))
            quote.dateAdded = daysAgo(quotes.count - index + (arguments.contains("-demo-backup-old") ? 60 : 0))
            quote.isFavorite = ["Seneca", "William Morris"].contains(quote.author) && !quote.source.hasPrefix("Letters")
            if quote.author == "William Morris", !arguments.contains("-demo-new") { show(quote.uuid) }
        }
        let gone = try library.add(QuoteDraft(text: "The unexamined life is not worth living.", author: "Socrates", source: "Apology"))
        try library.delete(gone, now: daysAgo(12))
        ByheartTheme.defaults.removeObject(forKey: BackupReminder.lastChangeKey)
        if arguments.contains("-demo-refusing") {
            Library.save = { context in
                isRefusing.toggle()
                if isRefusing { try context.failToSave() } else { try context.save() }
            }
            DailyQuote.isTurnedDown = true
        }
        return container
    }

    private static func daysAgo(_ days: Int) -> Date { Date(timeIntervalSinceNow: -Double(days) * 86_400) }

    @MainActor private static var isRefusing = false

    /// The same at every launch, like the id of a real quote.
    private static func id(of index: Int) -> UUID {
        UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", index))!
    }

    static var file: URL? {
        guard arguments.contains("-demo-import") else { return nil }
        var drafts = quotes
        drafts[0].note = "Read this one every birthday."
        drafts[0].tags.append("life")
        drafts[3].page = "Chapter 30"
        drafts[5].note = "For the reading group in May."
        drafts[5].tags.append("travel")
        drafts.append(QuoteDraft(text: "Simplify, simplify.", author: "Henry David Thoreau", source: "Walden", tags: ["simplicity"]))
        let backup = Backup(tags: [], quotes: drafts.enumerated().map { index, draft in
            Backup.Quote(
                id: index < quotes.count ? id(of: quotes.count - 1 - index) : id(of: index), text: draft.text, author: draft.author,
                source: draft.source, page: draft.page, note: draft.note, tags: draft.tags, dateAdded: daysAgo(index)
            )
        })
        let file = URL.temporaryDirectory.appending(path: "Demo import.json")
        try? backup.json().write(to: file)
        return file
    }

    /// The demo has unfinished quotes of its own, so it never touches real ones.
    @MainActor
    private static func resetDrafts() throws {
        let drafts = DraftStore(folder: .temporaryDirectory.appending(path: "Demo drafts", directoryHint: .isDirectory))
        DraftStore.shared = drafts
        if !arguments.contains("-demo-resumed") { drafts.forgetAll() }
        guard arguments.contains("-demo-unfinished") else { return }

        var new = UnfinishedQuote()
        new.draft = QuoteDraft(text: "There is no charm equal to tenderness of", author: "Jane Austen", source: "Emma", tags: ["life"])
        new.typedTag = "kin"
        try drafts.keep(new, in: .new)

        let sent = ["I can resist everything except temptation.", "We are all in the gutter, but some of us are looking at the stars."]
        for (index, text) in sent.enumerated() {
            var shared = UnfinishedQuote(from: QuoteDraft(text: text, source: "Lady Windermere\u{2019}s Fan"))
            shared.draft.author = "Oscar Wilde"
            shared.draft.note = "Read this to Claire before"
            try drafts.keep(shared, in: .share(shared.id), now: Date(timeIntervalSince1970: Double(index)))
        }

        var before = quotes[0]
        before.note = "Read this one every year."
        var edit = UnfinishedQuote(id: id(of: quotes.count - 1), from: before)
        edit.draft.note = "Read this one every birthday."
        try drafts.keep(edit, in: .edit(edit.id))
    }

    /// A save in memory cannot be made to fail.
    private static func onDisk() throws -> ModelContainer {
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).store")
        return try ModelContainer(for: Quote.self, Tag.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
    }

    /// Every launch starts the same way, except for the theme, which a test expects to be remembered.
    @MainActor
    private static func resetSettings() {
        let settings = ByheartTheme.defaults
        for key in [QuoteOrder.key, DailyQuote.isShownKey, DailyQuote.notifiesKey, DailyQuote.minutesKey, DailyQuote.planKey, DailyQuote.pagesKey, DailyQuote.topicsKey, DailyQuote.sourceKey, BackupReminder.snoozedKey] {
            settings.removeObject(forKey: key)
        }
        if arguments.contains("-demo-new") {
            CatalogFile.atLaunch.quotes.first.map { show($0.id) }
        } else {
            settings.set(DailySource.library.rawValue, forKey: DailyQuote.sourceKey)
        }
        let lastExport = arguments.contains("-demo-backup-old") ? daysAgo(40) : .now
        settings.set(arguments.contains("-demo-backup-due") ? 0 : lastExport.timeIntervalSince1970, forKey: BackupReminder.lastExportKey)
    }

    /// Makes this the quote of the day, so screenshots do not change from run to run.
    @MainActor
    private static func show(_ id: UUID) {
        let plan = DailyPlan(picks: [DailyPlan.day(of: .now): id])
        ByheartTheme.defaults.set(try? JSONEncoder().encode(plan), forKey: DailyQuote.planKey)
    }

    private static let long = QuoteDraft(text: "I went to the woods because I wished to live deliberately, to front only the essential facts of life, and see if I could not learn what it had to teach, and not, when I came to die, discover that I had not lived. I did not wish to live what was not life, living is so dear; nor did I wish to practise resignation, unless it was quite necessary. I wanted to live deep and suck out all the marrow of life, to live so sturdily and Spartan-like as to put to rout all that was not life, to cut a broad swath and shave close, to drive life into a corner, and reduce it to its lowest terms.", author: "Henry David Thoreau", source: "Walden", page: "Chapter 2")

    /// All long out of copyright.
    private static let quotes = [
        QuoteDraft(text: "It is not that we have a short space of time, but that we waste much of it.", author: "Seneca", source: "On the Shortness of Life", page: "1", note: "Read this one every January.", tags: ["time", "stoicism"]),
        QuoteDraft(text: "I went to the woods because I wished to live deliberately, to front only the essential facts of life, and see if I could not learn what it had to teach, and not, when I came to die, discover that I had not lived.", author: "Henry David Thoreau", source: "Walden", page: "Chapter 2", tags: ["simplicity", "life"]),
        QuoteDraft(text: "The mind converts and changes every hindrance to its activity into an aid.", author: "Marcus Aurelius", source: "Meditations", page: "V.20", tags: ["stoicism", "work"]),
        QuoteDraft(text: "Il faut cultiver notre jardin.", author: "Voltaire", source: "Candide, ou l\u{2019}Optimisme", tags: ["work", "fran\u{00E7}ais"]),
        QuoteDraft(text: "Have nothing in your houses that you do not know to be useful, or believe to be beautiful.", author: "William Morris", source: "The Beauty of Life", tags: ["design", "simplicity"]),
        QuoteDraft(text: "There is no frigate like a book\nTo take us lands away", author: "Emily Dickinson", tags: ["reading"]),
        QuoteDraft(text: "One cannot think well, love well, sleep well, if one has not dined well.", author: "Virginia Woolf", source: "A Room of One\u{2019}s Own", note: "Read out at dinner last spring, and everyone laughed. Good for my toast at Claire\u{2019}s wedding in June.", tags: ["life"]),
        QuoteDraft(text: "Begin at once to live, and count each separate day as a separate life.", author: "Seneca", source: "Letters to Lucilius", tags: ["time", "stoicism", "life"]),
    ]
}

/// Speaks one quote at an even pace, then waits for `finish`. The simulator has no microphone.
/// `-demo-voice-off` acts as if the microphone is not allowed, and `-demo-voice-real` uses the real thing.
@MainActor
@Observable
final class DemoVoice: VoiceInput {
    static var isReal: Bool { ProcessInfo.processInfo.arguments.contains("-demo-voice-real") }

    private(set) var phase = DotField.Phase.idle
    private(set) var heard = ""
    private(set) var sound = Sound.silence
    private var isCancelled = false

    func listen() async throws -> String {
        if ProcessInfo.processInfo.arguments.contains("-demo-voice-off") { throw VoiceProblem.notAllowed }
        let words = "The only way to have a friend is to be one.".split(separator: " ")
        phase = .listening
        isCancelled = false
        defer { (phase, heard, sound) = (.idle, "", .silence) }
        var beat = 0
        while phase == .listening {
            heard = words.prefix(max(0, beat / 3 - 1)).joined(separator: " ")
            let bands = (0..<39).map { (band: Int) -> Double in
                let turn = Double(band * 5 + beat * 3)
                return 0.5 + 0.5 * sin(turn)
            }
            let level: Double = 0.55 + 0.4 * sin(Double(beat) * 1.7)
            sound = Sound(level: level, bands: bands)
            beat += 1
            try await Task.sleep(for: .milliseconds(100))
            if isCancelled { throw CancellationError() }
        }
        try await Task.sleep(for: .seconds(1.5))
        if isCancelled { throw CancellationError() }
        return words.joined(separator: " ")
    }

    func finish() {
        guard phase == .listening else { return }
        (phase, sound) = (.writing, .silence)
    }

    func cancel() { isCancelled = true }
}
#endif
