import Foundation

/// Keeps what is in a form until it is saved or discarded, so closing the app in the middle of a quote loses nothing.
/// In files and not in the library, because half a quote should not be listed, found or exported.
public struct DraftStore: Sendable {
    /// Every form has its own, so what is typed in one never replaces what was left in another.
    public enum Place: Sendable {
        case new
        case edit(UUID)
        case share(UUID)

        fileprivate static let sharePrefix = "share-"

        fileprivate var fileName: String {
            switch self {
            case .new: "new.json"
            case .edit(let id): "edit-\(id).json"
            case .share(let id): "\(Self.sharePrefix)\(id).json"
            }
        }
    }

    /// What a file holds.
    private struct Kept: Codable {
        let date: Date
        let quote: UnfinishedQuote
    }

    private let folder: URL?

    /// Without a folder nothing is kept, and the form works as it is.
    public init(folder: URL?) {
        self.folder = folder
    }

    public func keep(_ quote: UnfinishedQuote, in place: Place, now: Date = .now) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Nobody can read it while the iPhone is locked. It can still be written then, and locking is one way to leave a form.
        let data = try JSONEncoder().encode(Kept(date: now, quote: quote))
        try data.write(to: folder.appending(path: place.fileName), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    /// Nil when nothing was left there, or nothing that can be read.
    public func quote(in place: Place) -> UnfinishedQuote? {
        (folder?.appending(path: place.fileName)).flatMap(read)?.quote
    }

    /// The latest first.
    public func leftInShareSheet() -> [UnfinishedQuote] {
        files.filter { $0.lastPathComponent.hasPrefix(Place.sharePrefix) }
            .compactMap(read)
            .sorted { $0.date > $1.date }
            .map(\.quote)
    }

    public func forget(_ place: Place) {
        if let folder { try? FileManager.default.removeItem(at: folder.appending(path: place.fileName)) }
    }

    public func forgetAll() {
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    private var files: [URL] {
        folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
    }

    private func read(_ file: URL) -> Kept? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }
}
