#if DEBUG
import Darwin
import Foundation
import SwiftData

public extension ModelContext {
    /// Tries to save while no file can grow, and fails with what SQLite says about a full disk.
    /// Tests need a store that really fails, because SwiftData recovers better from an error that is made up.
    func saveOnFullDisk() throws {
        guard hasChanges else { return }
        signal(SIGXFSZ, SIG_IGN)
        var usual = rlimit()
        getrlimit(RLIMIT_FSIZE, &usual)
        // Enough for SQLite to open the store and read it, as on a full iPhone, but not to add to it.
        var little = rlimit(rlim_cur: 32_768, rlim_max: usual.rlim_max)
        setrlimit(RLIMIT_FSIZE, &little)
        defer { setrlimit(RLIMIT_FSIZE, &usual) }
        do { try save() } catch { throw NSError(domain: "NSSQLiteErrorDomain", code: 13) }
        fatalError("There was room to save")
    }
}
#endif
