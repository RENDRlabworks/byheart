import ByheartCore
import Foundation
import SwiftData

/// Opens the one database that the app and the share extension both use, inside the App Group.
public enum ByheartStore {
    public enum Role {
        case app
        case shareExtension
        case inMemory
    }

    struct MissingAppGroup: LocalizedError {
        let name: String
        var errorDescription: String? { "The App Group \(name) is not available to this build." }
    }

    /// Only the app syncs. Two processes mirroring one store conflict with each other (Apple TN3164),
    /// so the extension just writes and the app uploads its quotes the next time it runs.
    @MainActor
    public static func open(_ role: Role) throws -> ModelContainer {
        let schema = Schema([Quote.self, Tag.self])
        let configuration = switch role {
        case .app:
            ModelConfiguration(schema: schema, url: try storeURL(), cloudKitDatabase: .private(setting("ByheartCloudContainer")))
        case .shareExtension:
            ModelConfiguration(schema: schema, url: try storeURL(), cloudKitDatabase: .none)
        case .inMemory:
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        return try open(schema, configuration)
    }

    /// SwiftData does not say why it could not open a library. When the iPhone is full, that is the reason to give.
    @MainActor
    static func open(_ schema: Schema, _ configuration: ModelConfiguration) throws -> ModelContainer {
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            try Library.checkRoom()
            throw error
        }
    }

    private static func storeURL() throws -> URL {
        try folder().appending(path: "Byheart.store")
    }

    /// The app and the share extension both reach this one.
    fileprivate static func folder() throws -> URL {
        let group = setting("ByheartAppGroup")
        guard let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw MissingAppGroup(name: group)
        }
        let folder = shared.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Both identifiers come from Config.xcconfig by way of Info.plist.
    private static func setting(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}

public extension DraftStore {
    /// Next to the library, so that the app can find what was left in the share sheet.
    private static func nextToTheLibrary() -> DraftStore {
        DraftStore(folder: try? ByheartStore.folder().appending(path: "Drafts", directoryHint: .isDirectory))
    }

    #if DEBUG
    /// The demo replaces this with its own, which starts empty.
    @MainActor static var shared = nextToTheLibrary()
    #else
    @MainActor static let shared = nextToTheLibrary()
    #endif
}
