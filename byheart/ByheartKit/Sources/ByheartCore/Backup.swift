import Foundation

/// The JSON export. Everything needed to rebuild the library on an empty phone.
public struct Backup: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public struct Tag: Codable, Equatable, Sendable {
        public var name: String
        public var color: String

        public init(name: String, color: String) {
            self.name = name
            self.color = color
        }
    }

    public struct Quote: Codable, Equatable, Sendable {
        public var id: UUID
        public var text: String
        public var author: String
        public var source: String
        public var page: String
        public var note: String
        public var tags: [String]
        public var dateAdded: Date
        public var favorite: Bool

        public init(
            id: UUID, text: String, author: String, source: String, page: String, note: String, tags: [String], dateAdded: Date,
            favorite: Bool = false
        ) {
            self.id = id
            self.text = text
            self.author = author
            self.source = source
            self.page = page
            self.note = note
            self.tags = tags
            self.dateAdded = dateAdded
            self.favorite = favorite
        }

        public var draft: QuoteDraft {
            QuoteDraft(text: text, author: author, source: source, page: page, note: note, tags: tags)
        }

        /// Only `text` is required, so a file written by hand or another tool still imports.
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func string(_ key: CodingKeys) throws -> String { try values.decodeIfPresent(String.self, forKey: key) ?? "" }
            id = try UUID(uuidString: string(.id)) ?? UUID()
            text = try string(.text)
            author = try string(.author)
            source = try string(.source)
            page = try string(.page)
            note = try string(.note)
            tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
            dateAdded = try values.decodeIfPresent(Date.self, forKey: .dateAdded) ?? Date()
            favorite = try values.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        }
    }

    public enum ReadError: LocalizedError, Equatable {
        case notABackup
        case newerVersion

        public var errorDescription: String? {
            switch self {
            case .notABackup: "This file is not a Byheart export, so nothing was imported."
            case .newerVersion: "This file came from a newer version of Byheart. Update the app, then import it again."
            }
        }
    }

    public var app = "Byheart"
    public var version = Backup.currentVersion
    public var exportedAt: Date
    public var tags: [Tag]
    public var quotes: [Quote]

    /// Newest first, so the same library always writes the same file. Compares the milliseconds
    /// the file keeps, or two quotes saved within one could swap places after an import.
    public init(exportedAt: Date = Date(), tags: [Tag], quotes: [Quote]) {
        self.exportedAt = exportedAt
        self.tags = tags.sorted { $0.name < $1.name }
        self.quotes = quotes.sorted {
            (Timestamp.milliseconds($1.dateAdded), $1.id.uuidString) < (Timestamp.milliseconds($0.dateAdded), $0.id.uuidString)
        }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        app = try values.decodeIfPresent(String.self, forKey: .app) ?? "Byheart"
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
        exportedAt = try values.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        tags = try values.decodeIfPresent([Tag].self, forKey: .tags) ?? []
        quotes = try values.decode([Quote].self, forKey: .quotes)
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(Timestamp.string(from: date))
        }
        return try encoder.encode(self)
    }

    public init(json: Data) throws {
        struct Header: Decodable { var version: Int? }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            let string = try value.decode(String.self)
            guard let date = Timestamp.date(from: string) else {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unreadable date \(string)")
            }
            return date
        }
        // Checked first, because a newer file may not decode at all.
        if let header = try? decoder.decode(Header.self, from: json), let version = header.version, version > Self.currentVersion {
            throw ReadError.newerVersion
        }
        do {
            self = try decoder.decode(Backup.self, from: json)
        } catch {
            throw ReadError.notABackup
        }
    }

    /// A quote as the library has it.
    public struct Saved: Sendable {
        let id: UUID
        let draft: QuoteDraft
        let isDeleted: Bool

        public init(id: UUID, draft: QuoteDraft, isDeleted: Bool = false) {
            self.id = id
            self.draft = draft
            self.isDeleted = isDeleted
        }
    }

    /// What an import does with every quote in the file.
    public struct Plan: Equatable, Sendable {
        /// Not in the library.
        public internal(set) var new: [Quote] = []
        /// In Recently Deleted, so they only have to be put back.
        public internal(set) var deleted: [UUID] = []
        public internal(set) var alreadySaved = 0
        /// Saved or put back quotes that lack something the file has.
        public internal(set) var differences: [Difference] = []
    }

    /// Matching is by id or by wording. Repeats inside the file itself are kept,
    /// because saving the same words twice on purpose is allowed.
    public func plan(for library: [Saved]) -> Plan {
        var plan = Plan()
        let byWords = Dictionary(grouping: library.filter { !$0.isDeleted }) { TextFold.duplicateKey($0.draft.text) }
        var byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { $0.isDeleted ? $1 : $0 })
        for quote in quotes {
            let draft = quote.draft
            guard draft.isSavable else { continue }
            let same = byID[quote.id]
            var matches = byWords[TextFold.duplicateKey(quote.text), default: []]
            if let same, !same.isDeleted { matches.insert(same, at: 0) }
            if !matches.isEmpty {
                plan.alreadySaved += 1
            } else if let same {
                plan.deleted.append(same.id)
                matches = [same]
                byID[same.id] = Saved(id: same.id, draft: same.draft)
            } else {
                plan.new.append(quote)
                byID[quote.id] = Saved(id: quote.id, draft: draft)
            }
            let found = matches.compactMap { Difference(id: $0.id, saved: $0.draft, file: draft) }
            // The same words can be saved more than once. When one of them has it all, nothing is missing.
            guard found.count == matches.count else { continue }
            if let difference = found.first(where: { $0.id == quote.id }) ?? found.min(by: { $0.count < $1.count }) {
                plan.differences.append(difference)
            }
        }
        return plan
    }
}

/// ISO 8601 in UTC with milliseconds. Built from whole milliseconds, because formatting a
/// fractional `Date` directly can lose one on every trip through a file.
enum Timestamp {
    static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    static func string(from date: Date) -> String {
        let total = milliseconds(date)
        let (seconds, millis) = (total.floorDiv(1000), total.floorMod(1000))
        let stamp = Date(timeIntervalSince1970: TimeInterval(seconds)).formatted(.iso8601)
        let padded = String(repeating: "0", count: 3 - String(millis).count) + String(millis)
        return stamp.dropLast() + "." + padded + "Z"
    }

    static func date(from string: String) -> Date? {
        if string.count == 24, string.hasSuffix("Z"), string.dropLast(4).last == ".", let millis = Int(string.dropLast().suffix(3)) {
            guard let whole = try? Date(string.prefix(19) + "Z", strategy: .iso8601) else { return nil }
            return Date(timeIntervalSince1970: (whole.timeIntervalSince1970 * 1000 + Double(millis)) / 1000)
        }
        return (try? Date(string, strategy: .iso8601))
            ?? (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}

private extension Int64 {
    func floorMod(_ divisor: Int64) -> Int64 { (self % divisor + divisor) % divisor }
    func floorDiv(_ divisor: Int64) -> Int64 { (self - floorMod(divisor)) / divisor }
}
