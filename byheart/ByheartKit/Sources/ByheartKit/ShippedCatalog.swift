import ByheartCore
import Foundation

public extension Catalog {
    /// The collection that came with this version of the app.
    static var shipped: Catalog? {
        Bundle.module.url(forResource: "quotes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap(Catalog.init)
    }
}
