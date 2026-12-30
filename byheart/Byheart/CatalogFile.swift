import ByheartCore
import ByheartKit
import Foundation

/// The collection of quotes to discover: the one in the app, or a newer one from the app's public repository.
/// Changing `quotes.json` on `main` reaches every phone within a day, without a new version of the app.
@MainActor
enum CatalogFile {
    static let atLaunch: Catalog = [Catalog.shipped, (try? Data(contentsOf: downloaded)).flatMap(Catalog.init)]
        .compactMap(\.self)
        .max { $0.version < $1.version } ?? Catalog()

    private static let address = URL(string: "https://raw.githubusercontent.com/RENDRlabworks/byheart/main/byheart/ByheartKit/Sources/ByheartKit/Resources/quotes.json")!
    private static let downloaded = URL.applicationSupportDirectory.appending(path: "quotes.json")
    private static let checkedKey = "byheartCatalogChecked"

    /// A newer collection, if there is one. Asks at most once a day and sends nothing about the reader.
    static func newer(than current: Catalog, now: Date = .now) async -> Catalog? {
        let settings = ByheartTheme.defaults
        guard abs(now.timeIntervalSince1970 - settings.double(forKey: checkedKey)) > 20 * 60 * 60 else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: address) else { return nil }
        settings.set(now.timeIntervalSince1970, forKey: checkedKey)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let found = Catalog(data), found.version > current.version else { return nil }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: downloaded, options: .atomic)
        return found
    }
}
