#if DEBUG
import Darwin
import Foundation
import SwiftData

public extension ModelContext {
    /// Tries to save while no file can grow, so that SQLite turns the change down but can still read the store.
    /// Tests need a save that really fails, because SwiftData recovers better from an error that is made up.
    /// The reason it gives is a full disk, which is the one that the screens have words for.
    func failToSave() throws {
        guard hasChanges else { return }
        signal(SIGXFSZ, SIG_IGN)
        var usual = rlimit()
        getrlimit(RLIMIT_FSIZE, &usual)
        // Enough to open the store again, but not to add to it.
        var little = rlimit(rlim_cur: 32_768, rlim_max: usual.rlim_max)
        setrlimit(RLIMIT_FSIZE, &little)
        defer { setrlimit(RLIMIT_FSIZE, &usual) }
        do { try save() } catch { throw NSError(domain: "NSSQLiteErrorDomain", code: 13) }
        fatalError("There was room to save")
    }
}
#endif
